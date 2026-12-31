import Foundation
import NearbyAircraftCore

/// The engraving of an aircraft in the color of its height.
public struct AircraftPortrait: Sendable, Equatable {
    public static let size = CGSize(width: 120, height: 120)

    public let drawing: LineDrawing
    /// For the glow around it.
    public let color: LineDrawing.Color

    /// - Parameter isClosest: Then it has the same color as on the radar.
    public init(of type: AircraftType, at altitude: Altitude, isClosest: Bool = false) {
        let center = CGPoint(x: Self.size.width / 2, y: Self.size.height / 2)
        let silhouette = Silhouette(of: type).elements(around: center, size: 96)
        let color = isClosest ? LineDrawing.Color.highlight : .height(altitude)
        var drawing = LineDrawing()
        drawing.engrave(silhouette, spacing: 1.8) { _ in color }
        self.drawing = drawing
        self.color = color
    }
}
