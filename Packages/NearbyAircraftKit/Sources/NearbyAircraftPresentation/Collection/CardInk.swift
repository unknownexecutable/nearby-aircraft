import NearbyAircraftCore

/// The ink in which the aircraft on a card is engraved. The rarer the type, the more colors of the evening sky it has.
public struct CardInk: Sendable, Equatable {
    /// From one edge of the aircraft to the other, as positions in ``EveningSky``.
    private let range: ClosedRange<Double>
    /// How far the colors move while the user tilts the device.
    private let shift: Double
    /// For the outline of an aircraft that the user has not seen yet.
    let outline: LineDrawing.Color

    init(_ scarcity: AircraftType.Scarcity) {
        (range, shift, outline) =
            switch scarcity {
            case .common: (0.38...0.72, 0.06, .evening(0.55))
            case .uncommon: (0.64...0.98, 0.12, .evening(0.82))
            case .rare: (0...0.3, 0.2, .evening(0.08))
            // The middle of all colors would be that of a common type.
            case .veryRare: (0...1, 0.45, .flash)
            }
    }

    /// Returns the color at a height of the aircraft in a picture, which does not move.
    ///
    /// - Parameter part: From 0 at the top to 1 at the bottom.
    func color(at part: Double) -> LineDrawing.Color {
        .evening(range.upperBound - part * (range.upperBound - range.lowerBound))
    }

    /// Returns the colors from one edge to the other, in sRGB and with the same distance between them.
    ///
    /// - Parameter tilt: From -1 to 1. The colors return at the ends of the range, so there is never an edge.
    public func colors(tilt: Double) -> [SIMD3<Double>] {
        (0...8).map { index in
            let position = Double(index) / 8 + tilt.clamped(to: -1...1) * shift / (range.upperBound - range.lowerBound)
            let folded = 1 - abs((position / 2 - (position / 2).rounded(.down)) * 2 - 1)
            return EveningSky.color(at: range.upperBound - folded * (range.upperBound - range.lowerBound))
        }
    }
}
