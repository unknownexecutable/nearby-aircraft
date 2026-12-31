import Foundation
import NearbyAircraftCore

/// The colors of a clear evening sky, from the horizon up.
///
/// Everywhere in the app they stand for height: an aircraft close to the ground is amber, and one far above it is blue.
enum EveningSky {
    /// From the horizon to the zenith, with the same distance between them.
    private static let colors = [
        SIMD3<Double>(0xFF, 0xAD, 0x4F), SIMD3(0xFF, 0xCF, 0x73), SIMD3(0xCC, 0xE0, 0x8C), SIMD3(0x73, 0xD6, 0xCC),
        SIMD3(0x7D, 0xB5, 0xFF),
    ].map { $0 / 255 }

    /// Few airliners fly higher.
    private static let highestAltitude: Feet = 40_000

    /// Returns red, green and blue in sRGB.
    ///
    /// - Parameter position: From 0 at the horizon to 1 at the zenith.
    static func color(at position: Double) -> SIMD3<Double> {
        let place = position.clamped(to: 0...1) * Double(colors.count - 1)
        let index = min(Int(place), colors.count - 2)
        return colors[index] + (colors[index + 1] - colors[index]) * (place - Double(index))
    }

    static func position(of altitude: Feet) -> Double { (altitude / highestAltitude).clamped(to: 0...1) }
}

extension LineDrawing.Color {
    /// The colors from one height to another.
    public static func heights(from lowest: Feet, to highest: Feet) -> [Self] {
        let (start, end) = (EveningSky.position(of: lowest), EveningSky.position(of: highest))
        return stride(from: 0, through: 1, by: 0.125).map { .evening(start + (end - start) * $0) }
    }

    /// The color of an aircraft. Without an altitude, it has none.
    public static func height(_ altitude: Altitude) -> Self {
        switch altitude {
        case .feet(let feet): .evening(EveningSky.position(of: feet))
        case .ground: .evening(0)
        case .unknown: .ink
        }
    }
}
