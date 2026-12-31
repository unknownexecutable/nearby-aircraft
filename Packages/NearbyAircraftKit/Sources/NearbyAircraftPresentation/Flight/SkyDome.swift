import Foundation
import NearbyAircraftCore

/// The sky over the user, seen from above. The horizon is at the edge, the zenith in the middle, and north is up.
public struct SkyDome: Sendable, Equatable {
    public static let size = CGSize(width: 140, height: 140)
    public let drawing: LineDrawing

    private static let center = CGPoint(x: size.width / 2, y: size.height / 2)
    private static let radius = 54.0

    /// - Parameters:
    ///   - type: `nil` if it is unknown.
    ///   - azimuth: The direction in which the user has to look.
    ///   - elevation: Above the horizon.
    ///   - color: Of the aircraft.
    public init(
        with type: AircraftType?,
        azimuth: Degrees,
        elevation: Degrees,
        heading: Degrees?,
        in color: LineDrawing.Color
    ) {
        var drawing = LineDrawing()
        for height in [0.0, 30, 60] {
            drawing.add(
                .circle(around: Self.center, radius: Self.distance(at: height)),
                .line(width: height == 0 ? 1.4 : 0.8),
                .evening(height / 90),
                opacity: height == 0 ? 0.9 : 0.5
            )
        }
        for direction in stride(from: 0.0, to: 360, by: 30) {
            let line = [LineDrawing.Element].line(
                from: Self.point(toward: direction, distance: Self.radius),
                to: Self.point(toward: direction, distance: Self.radius - 4)
            )
            drawing.add(line, .line(width: 0.9), .evening(0), opacity: 0.8)
        }
        let font = StrokeFont(height: 7, lineWidth: 1)
        for (letter, direction) in [("N", 0), ("E", 90), ("S", 180), ("W", 270)] as [(String, Degrees)] {
            let place = Self.point(toward: direction, distance: Self.radius + 9)
            drawing.write(
                letter,
                at: CGPoint(x: place.x, y: place.y - font.height / 2),
                in: font,
                direction == 0 ? .ink : .dimmedInk,
                alignment: .center
            )
        }
        // The user looks from the middle to the aircraft.
        let place = Self.point(toward: azimuth, distance: Self.distance(at: elevation))
        drawing.add(.line(from: Self.center, to: place), .dashedLine, .flash, opacity: 0.8)
        drawing.add(.circle(around: Self.center, radius: 1.8), .silhouette, .ink)

        var symbol = LineDrawing()
        if let type {
            symbol.add(Silhouette(of: type).elements(around: .zero, size: 24), .line(width: 3), .background)
            symbol.add(Silhouette(of: type).elements(around: .zero, size: 24), .silhouette, color)
        } else {
            symbol.add(.circle(around: .zero, radius: 4), .silhouette, color)
        }
        drawing.add(symbol, rotatedBy: heading ?? 0, around: place)
        self.drawing = drawing
    }

    /// From the middle.
    private static func distance(at elevation: Degrees) -> Double { radius * (1 - elevation / 90).clamped(to: 0...1) }

    private static func point(toward direction: Degrees, distance: Double) -> CGPoint {
        let angle = direction * radiansPerDegree
        return CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
    }
}
