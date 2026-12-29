import Foundation

/// The turn rate and the acceleration of an aircraft, estimated from its last reports.
struct Kinematics: Sendable, Hashable {
    /// Degrees per second, positive to the right.
    var turnRate: Double = 0
    /// Knots per second. `nil` if there is only one report.
    var acceleration: Double?

    /// Turns that nobody knows the end of fade with this time constant.
    static let turnTimeConstant: Seconds = 22

    /// In a coordinated turn, the rate is this factor times the tangent of the bank angle, divided by the speed in knots.
    static let turnFactor = 1091.0

    /// What a report tells about the velocity.
    struct Sample: Sendable {
        var timestamp: Timestamp
        var heading: Degrees?
        var groundSpeed: Knots
        /// Positive to the right. Aircraft only send it where a radar asks for it, for example in most of Europe.
        var rollAngle: Degrees?

        /// The turn rate at this moment. `nil` if the bank angle is unknown.
        var turnRate: Double? {
            rollAngle.map { Kinematics.turnFactor * tan($0 * radiansPerDegree) / max(40, groundSpeed) }
        }
    }

    /// Returns how far the aircraft will most likely turn.
    func turn(after duration: Seconds) -> Degrees {
        turnRate * Self.turnTimeConstant * (1 - exp(-duration / Self.turnTimeConstant))
    }
}

extension Kinematics {
    /// Estimates the averages between two samples. `nil` if they do not have what is needed or are too far apart.
    ///
    /// Headings and speeds are rounded and noisy, so a small difference is more likely noise than a turn. Each difference is
    /// multiplied by the gain of a one-step Kalman filter, `s² / (s² + 2 n² / dt²)`, where `s` is the spread of real turn
    /// rates (or accelerations), `n` the noise of a measurement and `dt` the interval.
    init?(from start: Sample, to end: Sample, isHelicopter: Bool) {
        let interval = end.timestamp - start.timestamp
        guard interval > 0.8, interval < 90, let heading = end.heading, let startHeading = start.heading else {
            return nil
        }
        let speed = end.groundSpeed
        let isSlow = speed < 130 || isHelicopter
        func gain(spread: Double, noise: Double) -> Double {
            spread * spread / (spread * spread + 2 * noise * noise / interval / interval)
        }
        // The heading is computed from the velocity, so its noise grows as the speed decreases.
        let turnGain = gain(spread: isHelicopter ? 4 : isSlow ? 2 : 1, noise: (isSlow ? 80 : 28) / max(40, speed))
        let speedGain = gain(spread: isSlow ? 0.2 : 0.3, noise: isSlow ? 1.2 : 0.5)
        // Turns and accelerations last about 20 seconds. The longer ago they may have begun, the more likely they are over.
        let persistence = min(1, 20 / interval)
        turnRate = signedDegrees(heading - startHeading) / interval * turnGain * persistence
        // In flight, a larger change means that one of the speeds is old.
        acceleration = ((speed - start.groundSpeed) / interval * speedGain).clamped(to: -2...2) * persistence
        // Hardly any aircraft turns at a bank angle of more than 60 degrees, so one of the headings is old.
        if abs(turnRate) * max(40, speed) > Self.turnFactor * tan(60 * radiansPerDegree) { return nil }
    }

    /// Returns the kinematics after a later interval, estimated from its averages and those of the interval before.
    ///
    /// The average turn rate is the one in the middle of the interval. In a turn that begins or ends, it has changed since
    /// then as it did before. Over more than a few seconds, such a trend does not last.
    func extrapolated(from previous: Kinematics, interval: Seconds) -> Kinematics {
        var copy = self
        copy.turnRate += (0.75 - interval / 20).clamped(to: 0...0.5) * (turnRate - previous.turnRate)
        return copy
    }
}
