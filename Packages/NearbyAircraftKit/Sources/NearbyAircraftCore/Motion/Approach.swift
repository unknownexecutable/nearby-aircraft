import Foundation

/// The approach to a runway that an aircraft is flying or about to begin.
///
/// The limits below were chosen with 3,000 recorded landings. One to three minutes before an airliner lands, the runway is right
/// in more than 95 % of the cases.
struct Approach: Sendable {
    enum Phase: Sendable {
        /// On the extended centerline, apart from small corrections.
        case linedUp
        /// Flying towards the extended centerline at an angle.
        case intercepting
        /// In a turn that leads to the extended centerline.
        case turning
    }

    let runway: Runway
    let phase: Phase

    /// Finds the most likely approach. `nil` if the aircraft does not look as if it were about to land.
    init?(of state: MotionState, among runways: [Runway]) {
        guard state.airframe != .helicopter, state.groundSpeed >= 45, state.verticalRate <= 300,
            let altitude = state.altitude.feet, let heading = state.heading
        else { return nil }
        var best: (approach: Approach, cost: Double)?
        for runway in runways where runway.isSuitable(for: state.airframe) {
            let height = altitude - runway.elevation
            let position = runway.relativePosition(of: state.position, heading: heading)
            // An aircraft that is touching down does not land on the parallel runway.
            if height < 300, runway.isBelow(position) { return nil }
            let distance = position.distanceToThreshold
            guard (0.2...25).contains(distance) else { continue }
            // The glide path is 318 feet high for every mile.
            let heights = (150 * distance - 500)...min(400 * distance + 2500, 700 * distance + 300)
            guard heights.contains(height) else { continue }
            let candidate = Candidate(runway: runway, position: position, height: height, state: state)
            guard let (phase, cost) = candidate.assessment, cost < best?.cost ?? .infinity else { continue }
            best = (Approach(runway: runway, phase: phase), cost)
        }
        guard let best else { return nil }
        self = best.approach
    }

    private init(runway: Runway, phase: Phase) {
        self.runway = runway
        self.phase = phase
    }
}

/// A runway that an aircraft could be about to land on.
private struct Candidate {
    let runway: Runway
    let position: Runway.RelativePosition
    /// Above the runway.
    let height: Feet
    let state: MotionState

    /// The phase and the cost of the approach, which is lower the more likely it is. `nil` if the aircraft is not on an
    /// approach to the runway.
    var assessment: (phase: Approach.Phase, cost: Double)? {
        if let cost = costOfTurning { return (.turning, cost) }
        if let cost = costWhenLinedUp { return (.linedUp, cost) }
        if let cost = costOfIntercepting { return (.intercepting, cost) }
        return nil
    }

    /// Crews select the runway heading when they expect to be cleared for the approach.
    private var isSelected: Bool {
        state.selectedHeading.map { abs(signedDegrees($0 - runway.heading)) < 5 } ?? false
    }

    private var costWhenLinedUp: Double? {
        let distance = position.distanceToThreshold
        let offset = abs(position.lateralOffset)
        guard abs(position.headingError) < 7, offset < 0.3 + 0.015 * distance,
            state.verticalRate < -150 || distance < 4 || isSelected
        else { return nil }
        return offset * 3 + Double(runway.airportRank) * 0.3 - (isSelected ? 1 : 0)
    }

    private var costOfIntercepting: Double? {
        let distance = position.distanceToThreshold
        let angle = abs(position.headingError)
        // Low enough to land, and on its way towards the extended centerline of an important airport.
        guard angle < 100, position.lateralOffset * position.headingError < 0, state.verticalRate < -300 || isSelected,
            distance < 15, height < 410 * distance + 1000, runway.airportRank < 3
        else { return nil }
        let offset = abs(position.lateralOffset)
        let time = offset / (state.groundSpeed * sin(angle * radiansPerDegree)) * 3600
        let distanceAtIntercept = distance - offset / tan(angle * radiansPerDegree)
        guard time < 240, distanceAtIntercept > 1.5 else { return nil }
        return 2 + time / 60 + Double(runway.airportRank) * 0.5 - (isSelected ? 3 : 0)
    }

    private var costOfTurning: Double? {
        let turnRate = state.significantTurnRate
        let distance = position.distanceToThreshold
        guard turnRate != 0, state.verticalRate < -100, distance > 2, distance < 20 else { return nil }
        let turn = state.turn(to: runway.heading)
        let radius = state.groundSpeed / 3600 / (abs(turnRate) * radiansPerDegree)
        // It has to be over at least a mile before the runway.
        guard turn < 130, distance - radius * sin(turn * radiansPerDegree) > 1 else { return nil }
        // Where the turn would end if it went on like this. An aircraft on the right has to turn to the right.
        let offset = position.lateralOffset * (turnRate < 0 ? -1 : 1)
        let finalOffset = abs(offset - radius * (1 - cos(turn * radiansPerDegree)))
        // A turn that fits this well tells more than anything else.
        return finalOffset < 0.4 ? finalOffset + Double(runway.airportRank) * 0.2 - 10 : nil
    }
}

extension Runway {
    /// Whether an aircraft at a position is above the runway and aligned with it.
    fileprivate func isBelow(_ position: RelativePosition) -> Bool {
        (displacement - length...0.2).contains(position.distanceToThreshold) && abs(position.lateralOffset) < 0.05
            && abs(position.headingError) < 7
    }
}
