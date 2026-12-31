import Foundation
import NearbyAircraftCore

/// A round map of the sky over the user, seen from above. The horizon is at the edge, the zenith in the middle, and north is up.
struct SkyMap: Sendable {
    let center: CGPoint
    let radius: Double

    func place(toward azimuth: Degrees, at elevation: Degrees) -> CGPoint {
        point(toward: azimuth, distance: distance(at: elevation))
    }

    /// From the middle.
    private func distance(at elevation: Degrees) -> Double { radius * (1 - elevation / 90).clamped(to: 0...1) }

    private func point(toward direction: Degrees, distance: Double) -> CGPoint {
        let angle = direction * radiansPerDegree
        return CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
    }

    /// Draws the horizon, the heights of 30 and 60 degrees, and the directions.
    func draw(in drawing: inout LineDrawing, font: StrokeFont) {
        for height in [0.0, 30, 60] {
            drawing.add(
                .circle(around: center, radius: distance(at: height)),
                .line(width: height == 0 ? 1.4 : 0.8),
                .evening(height / 90),
                opacity: height == 0 ? 0.9 : 0.5
            )
        }
        for direction in stride(from: 0.0, to: 360, by: 30) {
            let line = [LineDrawing.Element].line(
                from: point(toward: direction, distance: radius),
                to: point(toward: direction, distance: radius - 4)
            )
            drawing.add(line, .line(width: 0.9), .evening(0), opacity: 0.8)
        }
        for (letter, direction) in [("N", 0), ("E", 90), ("S", 180), ("W", 270)] as [(String, Degrees)] {
            let place = point(toward: direction, distance: radius + font.height + 2)
            drawing.write(
                letter,
                at: CGPoint(x: place.x, y: place.y - font.height / 2),
                in: font,
                direction == 0 ? .ink : .dimmedInk,
                alignment: .center
            )
        }
    }
}
