import Foundation
import NearbyAircraftCore

/// An aircraft as a small symbol that points in the direction of its flight.
public struct AircraftSymbol: Sendable, Equatable {
    public static let size = CGSize(width: 24, height: 24)
    public let drawing: LineDrawing

    /// Returns `nil` if the shape of the aircraft is not known.
    ///
    /// - Parameter type: The ICAO type code.
    public init?(of type: ShortCode, heading: Degrees?, in color: LineDrawing.Color) {
        guard let type = Atlas.bundled.aircraftType(type) else { return nil }
        let center = CGPoint(x: Self.size.width / 2, y: Self.size.height / 2)
        var symbol = LineDrawing()
        symbol.add(Silhouette(of: type).elements(around: .zero, size: Self.size.width - 1), .silhouette, color)
        var drawing = LineDrawing()
        drawing.add(symbol, rotatedBy: heading ?? 0, around: center)
        self.drawing = drawing
    }
}
