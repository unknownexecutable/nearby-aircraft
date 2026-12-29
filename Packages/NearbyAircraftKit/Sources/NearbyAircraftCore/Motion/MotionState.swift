import Foundation

/// What the flight model starts from. Positions are in a ``LocalProjection``.
struct MotionState: Sendable, Hashable {
    var position: LocalPoint
    /// See ``LocalProjection/eastScale(at:)``.
    var eastScale = 1.0
    /// Can be beyond 360 degrees to continue a turn.
    var heading: Degrees?
    var groundSpeed: Knots
    var altitude: Altitude
    var verticalRate: FeetPerMinute = 0
    /// Degrees per second, positive to the right.
    var turnRate: Double = 0
    /// Knots per second, or `nil` if it is unknown.
    var acceleration: Double?
    var selectedAltitude: Feet?
    /// True, unlike the one in a report.
    var selectedHeading: Degrees?
    var airframe: Airframe
}

extension MotionState {
    /// Slower turns could be turbulence, which affects slow aircraft more.
    var minimumTurnRate: Double { 22 / max(40, groundSpeed) }

    /// The turn rate within what the aircraft can do, or 0 if it is not turning.
    var significantTurnRate: Double {
        guard abs(turnRate) > minimumTurnRate else { return 0 }
        let maximumBankAngle: Degrees = airframe.isJet ? 30 : 45
        let limit = Kinematics.turnFactor * tan(maximumBankAngle * radiansPerDegree) / max(40, groundSpeed)
        return turnRate.clamped(to: -limit...limit)
    }

    /// Returns how far the aircraft has to turn to a heading in the direction of its current turn.
    func turn(to target: Degrees) -> Degrees {
        compassDegrees((target - (heading ?? 0)) * (turnRate < 0 ? -1 : 1))
    }
}

/// Where an aircraft is drawn at the moment, which can differ from where a new report says it is.
struct DisplayedPosition: Sendable, Hashable {
    var position: LocalPoint
    var heading: Degrees
}
