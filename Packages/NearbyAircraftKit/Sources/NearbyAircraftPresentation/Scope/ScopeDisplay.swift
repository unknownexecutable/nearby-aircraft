import Foundation
import NearbyAircraftCore

/// The screen of a radar whose antenna stands where the user is.
///
/// The antenna turns. When its beam meets an aircraft, an echo appears on the screen, and it glows for some turns.
struct ScopeDisplay: Sendable {
    struct Echo: Sendable {
        let track: Track
        /// Seen from the antenna.
        let position: LocalPoint
        let altitude: Altitude
        let time: Timestamp
        /// Where the aircraft will be in the next half a minute.
        let course: [LocalPoint]
        /// It changes a little from one turn to the next, because an aircraft reflects more from some sides than from others.
        let strength: Double
    }

    /// Radars at airports need about as long.
    static let turnDuration: Seconds = 4.8
    /// After that, an echo cannot be seen any more.
    static let glowDuration: Seconds = 10 * turnDuration
    /// Like a mast on a roof.
    private static let antennaHeight: Feet = 40

    /// Oldest first.
    private(set) var echoes: [Echo] = []
    /// Aircraft that the beam cannot reach, because they are below the horizon.
    private(set) var hiddenAircraft: Set<AircraftAddress> = []
    private var time: Timestamp?

    init() {}

    /// The last echo of each aircraft that the beam has met in its last turn.
    var latestEchoes: [AircraftAddress: Echo] {
        guard let time else { return [:] }
        // An aircraft that moves with the beam is met a little later than after a full turn.
        let recent = echoes.lazy.filter { time - $0.time < 1.5 * Self.turnDuration }
        return Dictionary(recent.map { ($0.track.address, $0) }) { $1 }
    }

    /// Where the beam points, from 0 to 360 and clockwise from north. On all devices it is the same.
    static func beamDirection(at date: Date) -> Degrees {
        compassDegrees(date.timeIntervalSinceReferenceDate / turnDuration * 360)
    }

    /// Lets the antenna turn until a point in time.
    mutating func advance(to time: Timestamp, date: Date, in scene: SkyScene?) {
        // The user has set the clock of the device back. Nothing on the screen would ever fade.
        if let last = self.time, last - time > 5 { self = ScopeDisplay() }
        let last = self.time ?? time
        // The frames do not always arrive in the right order.
        guard time > last || self.time == nil else { return }
        self.time = time
        echoes.removeAll { time - $0.time > Self.glowDuration }
        guard let scene else { return }
        hiddenAircraft.formIntersection(scene.flights.map(\.id))
        // After a pause, only the last turn has left something on the screen.
        let duration = min(time - last, Self.turnDuration)
        let direction = Self.beamDirection(at: date.addingTimeInterval(-duration))
        let elevation = scene.groundElevation
        var newEchoes: [Echo] = []
        for flight in scene.flights {
            let part = Self.partUntilContact(with: flight, from: time - duration, to: time, startingAt: direction)
            guard let echoTime = part.map({ time - duration + $0 * duration }),
                let point = flight.trajectory.point(at: echoTime),
                // A new prediction can move an aircraft across the beam.
                echoTime - (latestEchoes[flight.id]?.time ?? .distantPast) > Self.turnDuration / 2
            else { continue }
            guard Self.isAboveHorizon(point, from: elevation, over: scene.groundElevation(near: point.position)) else {
                hiddenAircraft.insert(flight.id)
                continue
            }
            hiddenAircraft.remove(flight.id)
            let course = [0.0, 10, 20, 30].compactMap { flight.trajectory.point(at: echoTime + $0)?.position }
            newEchoes.append(
                Echo(
                    track: flight.track,
                    position: point.position,
                    altitude: point.altitude,
                    time: echoTime,
                    course: course,
                    strength: 0.8 + 0.2
                        * RandomSequence.number(for: UInt64(flight.id.rawValue), UInt64(max(0, echoTime.seconds)))
                )
            )
        }
        echoes += newEchoes.sorted { $0.time < $1.time }
    }

    // MARK: The beam in the hand of the user

    /// What the beam has left on the screen when the user has turned it.
    ///
    /// They can also turn it back. So it does not matter what was on the screen before.
    ///
    /// - Parameter time: Of the sky.
    init(at time: Timestamp, after turn: BeamTurn.State, in scene: SkyScene?) {
        self.time = time
        guard let scene else { return }
        for flight in scene.flights {
            for index in 0..<5 {
                guard let age = Self.turnsSinceContact(with: flight, index, at: time, after: turn),
                    let point = flight.trajectory.point(at: Self.time(time, turnsAgo: age, turn))
                else { continue }
                let elevation = scene.groundElevation
                // Lower ground only lets the antenna see farther, and the search for it takes time.
                let isAboveHorizon =
                    Self.isAboveHorizon(point, from: elevation, over: elevation)
                    || Self.isAboveHorizon(point, from: elevation, over: scene.groundElevation(near: point.position))
                guard isAboveHorizon else {
                    if index == 0 { hiddenAircraft.insert(flight.id) }
                    continue
                }
                let echoTime = Self.time(time, turnsAgo: age, turn)
                echoes.append(
                    Echo(
                        track: flight.track,
                        position: point.position,
                        altitude: point.altitude,
                        // It fades as if the beam had turned by itself.
                        time: time - age * Self.turnDuration,
                        course: [0.0, 10, 20, 30].compactMap { flight.trajectory.point(at: echoTime + $0)?.position },
                        strength: 0.9
                    )
                )
            }
        }
        echoes.sort { $0.time < $1.time }
    }

    /// Returns the time of the sky when the beam was some turns farther back.
    private static func time(_ time: Timestamp, turnsAgo age: Double, _ turn: BeamTurn.State) -> Timestamp {
        let handTurns = min(age, turn.count)
        // Before that, it has turned by itself.
        return time - handTurns * BeamTurn.leadPerTurn - (age - handTurns) * turnDuration
    }

    /// Returns how many turns ago the beam has met an aircraft, or `nil` if that is not known.
    ///
    /// - Parameter index: 0 for the last time, and 1 for the time before.
    private static func turnsSinceContact(
        with flight: Flight,
        _ index: Int,
        at time: Timestamp,
        after turn: BeamTurn.State
    ) -> Double? {
        func bearing(_ age: Double) -> Degrees? {
            flight.trajectory.point(at: Self.time(time, turnsAgo: age, turn))?.position.bearing
        }
        guard let first = bearing(0) else { return nil }
        var age = Double(index) + compassDegrees(turn.direction - first) / 360
        // The aircraft moves while the beam turns, so the first guess is not exact.
        for _ in 0..<6 {
            guard let bearing = bearing(age) else { return nil }
            let correction = signedDegrees(turn.direction - bearing - age * 360) / 360
            age += correction
            if abs(correction) < 0.002 { return age < 0 ? nil : age }
        }
        // It passes the antenna so closely that it is faster than the beam.
        return nil
    }

    // MARK: The beam that turns by itself

    /// Returns when the beam meets an aircraft between two points in time, from 0 to 1, or `nil` if it does not.
    ///
    /// - Parameter direction: Of the beam at the start.
    private static func partUntilContact(
        with flight: Flight,
        from start: Timestamp,
        to end: Timestamp,
        startingAt direction: Degrees
    ) -> Double? {
        guard let first = flight.trajectory.point(at: start)?.position.bearing,
            let last = flight.trajectory.point(at: end)?.position.bearing
        else { return nil }
        let angle = compassDegrees(first - direction)
        // The aircraft moves while the beam turns.
        let approach = (end - start) / turnDuration * 360 - signedDegrees(last - first)
        return angle < approach ? angle / approach : nil
    }

    /// Whether the curvature of the Earth does not hide an aircraft from the antenna.
    ///
    /// The air bends the beam a little downwards. A radar sees about 15 percent farther than the eye. It would see less behind
    /// mountains, which the atlas does not contain.
    ///
    /// - Parameters:
    ///   - elevation: Of the ground at the antenna.
    ///   - distantElevation: Of the ground below the aircraft.
    private static func isAboveHorizon(
        _ point: TrajectoryPoint,
        from elevation: Feet,
        over distantElevation: Feet
    ) -> Bool {
        if point.altitude.isGround { return false }
        guard let altitude = point.altitude.feet else { return true }
        // Between a hill and a plain, the lower ground is what gets into the way.
        let ground = min(elevation, distantElevation)
        let heights = [elevation + antennaHeight - ground, max(0, altitude - ground)]
        return point.position.distance < heights.reduce(0) { $0 + 1.23 * $1.squareRoot() }
    }
}
