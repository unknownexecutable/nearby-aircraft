import Foundation
import NearbyAircraftCore

/// The beam of the antenna on the screen, and the glow behind it.
public struct ScopeBeam: Sendable {
    /// How bright something is at a point of the turn that ends at the beam.
    public struct GlowStop: Sendable {
        /// From 0, where the beam was a turn ago, to 1 at the beam. That is clockwise.
        public let location: Double
        public let opacity: Double
    }

    /// Clockwise from north.
    public let direction: Degrees

    /// The ground is always visible, and brightest where the beam has just been.
    public static let groundGlow = stops { 0.4 + 0.6 * exp(-$0 / 1.3) }
    /// The phosphor glows even where nothing is.
    public static let haze = stops { 0.12 * exp(-$0 / 0.2) }

    /// - Parameter opacity: At a time after the beam.
    private static func stops(opacity: (Seconds) -> Double) -> [GlowStop] {
        // Close to the beam the brightness changes faster.
        (0...24).reversed().map { index in
            let part = pow(Double(index) / 24, 2)
            return GlowStop(location: 1 - part, opacity: opacity(part * ScopeDisplay.turnDuration))
        }
    }
}
