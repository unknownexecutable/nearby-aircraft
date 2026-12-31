import Foundation
import NearbyAircraftCore

/// The beam of the antenna on the screen, and the glow behind it.
public struct ScopeBeam: Sendable {
    /// How bright something is at a point of the turn that ends at the beam.
    public struct GlowStop: Sendable {
        /// From 0, where the beam was a turn ago, to 1 at the beam. That is clockwise.
        public let location: Double
        /// Red, green and blue in sRGB.
        public let color: SIMD3<Double>
        public let opacity: Double
    }

    /// Clockwise from north.
    public let direction: Degrees

    /// Where it points at a time. On all devices it is the same.
    public static func direction(at date: Date) -> Degrees { ScopeDisplay.beamDirection(at: date) }

    /// The ground is always visible, and brightest where the beam has just been.
    public static let groundGlow = stops { 0.4 + 0.6 * exp(-$0 / 1.3) }
    /// What the beam adds to the colors of the ground.
    public static let freshLight = stops { 0.85 * exp(-$0 / 0.8) }
    /// The phosphor glows even where nothing is.
    public static let haze = stops { 0.16 * exp(-$0 / 0.26) }

    /// - Parameter opacity: At a time after the beam.
    private static func stops(opacity: (Seconds) -> Double) -> [GlowStop] {
        // Close to the beam the brightness changes faster.
        (0...24).reversed().map { index in
            let part = pow(Double(index) / 24, 2)
            let age = part * ScopeDisplay.turnDuration
            return GlowStop(location: 1 - part, color: color(after: age), opacity: opacity(age))
        }
    }

    /// The tube of an old radar flashes in blue, and what glows on is green.
    private static func color(after age: Seconds) -> SIMD3<Double> {
        let (flash, glow) = (LineDrawing.Color.flash.components, LineDrawing.Color.evening(0.7).components)
        return glow + (flash - glow) * exp(-age / 0.3)
    }
}
