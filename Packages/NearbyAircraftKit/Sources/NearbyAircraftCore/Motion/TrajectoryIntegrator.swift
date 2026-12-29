import Foundation

/// A flight model that moves an aircraft forward in steps of two seconds.
///
/// A straight line is wrong as soon as an aircraft does something, so the model knows what aircraft usually do next. A turn
/// ends at the heading selected on the autopilot or lined up with a runway. A climb levels off at the selected altitude.
/// Jets fly at most 250 knots below 10,000 feet. On an approach, an aircraft follows the glide path, slows down and lands.
/// The numbers fit recorded flights, see `RecordedFlightTests`.
struct TrajectoryIntegrator: Sendable {
    // MARK: State

    private(set) var position: LocalPoint
    /// Not wrapped at 360 degrees, so that it can be interpolated.
    private(set) var heading: Degrees
    private(set) var groundSpeed: Knots
    /// 0 if it is unknown.
    private(set) var altitude: Feet
    /// Whether the aircraft has crossed the threshold of its runway. It then stands still.
    private(set) var hasLanded = false

    let hasAltitude: Bool
    /// Without a heading, on the ground or below 20 knots, an aircraft stays where it is.
    let isMoving: Bool
    /// The runway that the aircraft is lined up with or about to intercept.
    private(set) var runway: Runway?

    // MARK: Parameters

    private enum LevelOff: Sendable {
        /// Ends smoothly at the selected altitude.
        case capture(Feet)
        /// The aircraft has almost arrived at the selected altitude, with little vertical speed left.
        case settle(Feet)
    }

    private let eastScale: Double
    private let initialAltitude: Feet
    private let verticalRate: FeetPerMinute
    /// `nil` if the aircraft does not level off soon.
    private let levelOff: LevelOff?
    private let isJet: Bool
    /// 0 for aircraft that need no runway.
    private let approachSpeed: Knots

    /// Degrees per second, or 0 when the turn is over.
    private var turnRate: Double
    /// `nil` if nothing tells where the turn ends. It then fades.
    private var remainingTurn: Degrees?
    private let minimumTurnRate: Double
    /// Knots per second.
    private var acceleration: Double
    private var isEstablished = false
    /// The distance to the threshold and the height above the glide path when the aircraft was established.
    private var glidePathEntry: (distance: NauticalMiles, deviation: Feet)?

    /// 3 degrees, in feet per nautical mile.
    private static let glidePathSlope = 318.0

    init(_ state: MotionState, runways: [Runway]) {
        position = state.position
        eastScale = state.eastScale
        heading = state.heading ?? 0
        groundSpeed = state.groundSpeed
        hasAltitude = state.altitude.feet != nil
        altitude = state.altitude.feet ?? 0
        initialAltitude = altitude
        verticalRate = state.verticalRate
        levelOff = Self.levelOff(from: altitude, verticalRate, selected: state.selectedAltitude)
        isJet = state.airframe.isJet
        approachSpeed = state.airframe.approachSpeed ?? 0
        // What the climb or the descent contributes to the measured acceleration is computed anew in every step.
        let contribution =
            hasAltitude ? groundSpeed * (Self.speedRatio(from: altitude, to: altitude + verticalRate / 60) - 1) : 0
        acceleration = state.acceleration.map { $0 - contribution } ?? 0
        isMoving = state.heading != nil && !state.altitude.isGround && state.groundSpeed >= 20
        let approach = isMoving ? Approach(of: state, among: runways) : nil
        runway = approach?.runway
        // The small turns of an aircraft that is lined up with a runway are corrections.
        turnRate = isMoving && approach?.phase != .linedUp ? state.significantTurnRate : 0
        minimumTurnRate = state.minimumTurnRate
        remainingTurn = Self.remainingTurn(of: state, on: approach)
    }

    // MARK: Advancing

    /// - Returns: `false` if the aircraft does not move or has landed.
    @discardableResult
    mutating func advance() -> Bool {
        guard isMoving, !hasLanded else { return false }
        // Steering towards the runway begins when the current turn is over.
        var approach = turnRate == 0 ? runway?.relativePosition(of: position, heading: heading) : nil
        let rate = nextTurnRate(approach)
        if let position = approach, position.distanceToThreshold < 0.05 {
            hasLanded = isEstablished && position.distanceToThreshold > -0.2 && abs(position.lateralOffset) < 0.3
            if hasLanded { return false }
            // The aircraft has missed the runway and flies on.
            (runway, approach) = (nil, nil)
        }
        let previousAltitude = altitude
        if hasAltitude { updateAltitude(approach) }
        updateSpeed(previousAltitude, approach)

        // Moving along the heading in the middle of the step makes a turn a true arc.
        let dt = Trajectory.stepDuration
        let direction = (heading + rate * dt / 2) * radiansPerDegree
        let distance = groundSpeed * dt / 3600
        position.x += sin(direction) * distance * eastScale
        position.y += cos(direction) * distance
        heading += rate * dt
        return true
    }

    private mutating func nextTurnRate(_ approach: Runway.RelativePosition?) -> Double {
        if turnRate != 0 { return continueTurn() }
        guard let approach else { return 0 }
        let limit = min(3, 420 / groundSpeed)
        if !isEstablished {
            // The aircraft holds its heading until a normal turn from here ends on the centerline. If it has already crossed
            // the centerline, it turns back.
            let turnRadius = groundSpeed / 3600 / (limit * radiansPerDegree)
            let turnWidth = turnRadius * (1 - cos(approach.headingError * radiansPerDegree))
            isEstablished =
                abs(approach.headingError) < 7 || approach.lateralOffset * approach.headingError > 0
                || abs(approach.lateralOffset) <= turnWidth + 0.04
        }
        guard isEstablished else { return 0 }
        // The landing system tells the crew the angle between the aircraft and the centerline, as seen from the runway.
        // They steer towards the centerline at twice this angle.
        let deviation = approach.lateralOffset / max(0.5, approach.distanceToThreshold) / radiansPerDegree
        let interceptAngle = (-2 * deviation).clamped(to: -25...25)
        return ((interceptAngle - approach.headingError) / 8).clamped(to: -limit...limit)
    }

    /// Returns the average turn rate of the next step.
    private mutating func continueTurn() -> Double {
        let dt = Trajectory.stepDuration
        guard let remaining = remainingTurn else {
            let turn = Kinematics(turnRate: turnRate).turn(after: dt)
            turnRate -= turn / Kinematics.turnTimeConstant
            if abs(turnRate) < minimumTurnRate { turnRate = 0 }
            return turn / dt
        }
        // The turn eases out as it comes to its end.
        let rate = min(abs(turnRate), 0.3 * remaining + 0.1)
        let direction: Double = turnRate < 0 ? -1 : 1
        remainingTurn = remaining - rate * dt
        if remaining - rate * dt <= 0.2 { turnRate = 0 }
        return direction * rate
    }

    private mutating func updateAltitude(_ approach: Runway.RelativePosition?) {
        if isEstablished, let approach, let runway {
            // The deviation from the glide path at the beginning shrinks to zero at the threshold.
            let distance = approach.distanceToThreshold
            let slope = Self.glidePathSlope
            let entry = glidePathEntry ?? (distance, altitude - runway.elevation - slope * distance)
            glidePathEntry = entry
            let target = runway.elevation + slope * distance + entry.deviation * distance / entry.distance
            // An aircraft below the glide path hardly climbs until it meets it. One that is much too high descends with at most
            // 6,000 feet per minute.
            altitude = max(0, target.clamped(to: (altitude - 200)...(altitude + 5)))
        } else if abs(verticalRate) >= 150 {
            altitude = nextAltitude()
        }
    }

    private func nextAltitude() -> Feet {
        let dt = Trajectory.stepDuration
        let direction: Double = verticalRate < 0 ? -1 : 1
        // The rate of climb decreases with altitude.
        let rate = abs(verticalRate) * (verticalRate > 0 ? max(0.5, 1 - (altitude - initialAltitude) / 20_000) : 1)
        switch levelOff {
        case nil: return max(0, altitude + direction * rate * dt / 60)
        case .capture(let selected):
            let remaining = selected - altitude
            guard remaining * verticalRate > 0 else { return altitude }
            return max(0, altitude + direction * min(rate, abs(remaining) * 6) * dt / 60)
        case .settle(let selected):
            let remaining = selected - altitude
            return max(0, altitude + (remaining < 0 ? -1 : 1) * min(abs(verticalRate), abs(remaining) * 6) * dt / 60)
        }
    }

    private mutating func updateSpeed(_ previousAltitude: Feet, _ approach: Runway.RelativePosition?) {
        let dt = Trajectory.stepDuration
        // A measured acceleration fades within about half a minute.
        acceleration *= 1 - dt / 34
        var change = acceleration * dt

        if altitude != previousAltitude { groundSpeed *= Self.speedRatio(from: previousAltitude, to: altitude) }
        if hasAltitude, isJet {
            // Below 10,000 feet the limit is 250 knots indicated. Descending jets slow down for it, climbing ones
            // accelerate once they are above.
            let indicatedAirspeed = groundSpeed * Self.airspeedRatio(at: altitude)
            if verticalRate < -300, altitude < 11_000, indicatedAirspeed > 255 { change = min(change, -0.4 * dt) }
            if verticalRate > 500, (10_000..<14_000).contains(altitude), indicatedAirspeed < 300 {
                change = max(change, (14_000 - altitude) / 8000 * dt)
            }
        }
        if let approach, isEstablished, groundSpeed > approachSpeed {
            // The speed above that of the landing decreases within a minute on the last miles, and more slowly before.
            let timeConstant = max(62, 36 * (approach.distanceToThreshold - 2.3))
            change = min(change, (approachSpeed - groundSpeed) * dt / timeConstant)
        }
        // In the air, an aircraft does not become slower than for its landing.
        groundSpeed = max(min(groundSpeed, approachSpeed), groundSpeed + change)
    }

    // MARK: Starting conditions

    /// The approximate ratio of indicated to true airspeed in the standard atmosphere.
    private static func airspeedRatio(at altitude: Feet) -> Double {
        pow(1 - 6.8756e-6 * min(altitude, 36_000), 2.128)
    }

    /// How a climb or a descent changes the speed over the ground.
    ///
    /// Crews hold the indicated airspeed, which is a higher speed over the ground in thinner air. Above 28,000 feet, they hold
    /// the Mach number instead, and the speed hardly changes.
    private static func speedRatio(from altitude: Feet, to newAltitude: Feet) -> Double {
        altitude < 28_000 ? airspeedRatio(at: altitude) / airspeedRatio(at: newAltitude) : 1
    }

    /// During an approach, the crew selects the altitude for a missed approach, far above. An aircraft that moves away from the
    /// selected altitude therefore continues, unless it is close to it and slow. In that case it has just arrived, and the
    /// remaining vertical speed is the end of leveling off.
    private static func levelOff(from altitude: Feet, _ verticalRate: FeetPerMinute, selected: Feet?) -> LevelOff? {
        guard let selected else { return nil }
        if (selected - altitude) * verticalRate > 0 { return .capture(selected) }
        return abs(selected - altitude) <= 150 && abs(verticalRate) <= 1000 ? .settle(selected) : nil
    }

    /// Returns `nil` if nothing tells where the turn ends.
    private static func remainingTurn(of state: MotionState, on approach: Approach?) -> Degrees? {
        // A helicopter in a tight turn is circling over something.
        if state.airframe == .helicopter { return abs(state.significantTurnRate) > 3 ? .infinity : nil }
        // The aircraft turns to the runway, or first to a selected heading on which it will intercept the approach.
        var turns: [Degrees] = []
        if let approach, approach.phase == .turning { turns.append(state.turn(to: approach.runway.heading)) }
        if let selectedHeading = state.selectedHeading { turns.append(state.turn(to: selectedHeading)) }
        // If it were more than half a circle, the aircraft would have turned the other way.
        return turns.filter { $0 <= 200 }.min()
    }
}
