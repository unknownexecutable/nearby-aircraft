import NearbyAircraftCore

/// The ink in which the aircraft on a card is engraved. The rarer the type, the more colors of the evening sky it has.
public struct CardInk: Sendable, Equatable {
    /// From one edge of the aircraft to the other, as positions in ``EveningSky``.
    private let range: ClosedRange<Double>
    /// How far the colors move while the user tilts the device.
    private let shift: Double

    init(_ scarcity: AircraftType.Scarcity) {
        (range, shift) =
            switch scarcity {
            case .common: (0.38...0.72, 0.06)
            case .uncommon: (0.64...0.98, 0.12)
            case .rare: (0...0.3, 0.2)
            case .veryRare: (0...1, 0.45)
            }
    }

    /// For pictures, which do not move.
    var color: LineDrawing.Color { .evening((range.lowerBound + range.upperBound) / 2) }

    /// Returns the colors from one edge to the other, in sRGB and with the same distance between them.
    ///
    /// - Parameter tilt: From -1 to 1. The colors return at the ends of the range, so there is never an edge.
    public func colors(tilt: Double) -> [SIMD3<Double>] {
        (0...8).map { index in
            let position = Double(index) / 8 + tilt.clamped(to: -1...1) * shift / (range.upperBound - range.lowerBound)
            let folded = 1 - abs((position / 2 - (position / 2).rounded(.down)) * 2 - 1)
            return EveningSky.color(at: range.lowerBound + folded * (range.upperBound - range.lowerBound))
        }
    }
}
