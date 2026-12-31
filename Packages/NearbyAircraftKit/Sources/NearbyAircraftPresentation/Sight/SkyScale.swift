import Foundation
import NearbyAircraftCore

/// Draws the horizon, and scales for the direction and the height above it.
struct SkyScale {
    let projection: SightProjection
    /// In front of a picture, colors would be hard to see.
    let isOnPicture: Bool

    private static let font = StrokeFont(height: 9, lineWidth: 1.1)

    func add(to drawing: inout LineDrawing) {
        addGround(to: &drawing)
        for elevation in stride(from: 10.0, through: 80, by: 10) {
            let isMain = elevation.truncatingRemainder(dividingBy: 30) == 0
            drawing.add(
                circle(at: elevation),
                .line(width: isMain ? 0.9 : 0.7),
                isOnPicture ? .phosphor : .evening(elevation / 90),
                opacity: isMain ? 0.6 : 0.3
            )
        }
        addDirections(to: &drawing)
        addElevations(to: &drawing)
    }

    private func circle(at elevation: Degrees) -> [LineDrawing.Element] {
        projection.line(
            through: stride(from: 0, through: 360, by: 3).lazy.map { SIMD3(azimuth: $0, elevation: elevation) }
        )
    }

    /// The ground is hatched as in a technical drawing.
    private func addGround(to drawing: inout LineDrawing) {
        let color: LineDrawing.Color = isOnPicture ? .phosphor : .evening(0.03)
        drawing.add(circle(at: 0), .line(width: 1.2), color, opacity: 0.9)
        let hatching = stride(from: 0, to: 360, by: 0.6).flatMap { azimuth in
            projection.line(
                through: [
                    SIMD3(azimuth: azimuth, elevation: -0.15), SIMD3(azimuth: azimuth - 0.45, elevation: -0.75),
                ]
            )
        }
        drawing.add(hatching, .line(width: 0.6), color, opacity: 0.4)
    }

    private func addDirections(to drawing: inout LineDrawing) {
        let marks = stride(from: 0.0, to: 360, by: 5).flatMap { azimuth in
            let height = azimuth.truncatingRemainder(dividingBy: 10) == 0 ? 1.2 : 0.6
            return projection.line(
                through: [SIMD3(azimuth: azimuth, elevation: 0), SIMD3(azimuth: azimuth, elevation: height)]
            )
        }
        drawing.add(marks, .line(width: 0.8), .phosphor, opacity: 0.8)
        for azimuth in stride(from: 0, to: 360, by: 15) {
            guard let point = projection.point(toward: SIMD3(azimuth: Double(azimuth), elevation: -1.9)) else {
                continue
            }
            let isMain = azimuth.isMultiple(of: 45)
            // Headings are written with three digits.
            let text = isMain ? Compass.abbreviation(for: Double(azimuth)) : String(String(1000 + azimuth).dropFirst())
            write(text, at: point, opacity: isMain ? 1 : 0.7, to: &drawing)
        }
    }

    /// Writes the height of each circle where it crosses the middle of the screen.
    private func addElevations(to drawing: inout LineDrawing) {
        guard let azimuth = projection.azimuthOfCenter else { return }
        for elevation in stride(from: 10, through: 80, by: 10) {
            let direction = SIMD3(azimuth: azimuth - 9, elevation: Double(elevation))
            guard let point = projection.point(toward: direction) else { continue }
            write("\(elevation)°", at: point, opacity: 0.7, to: &drawing)
        }
    }

    private func write(_ text: String, at center: CGPoint, opacity: Double, to drawing: inout LineDrawing) {
        guard projection.bounds.contains(center) else { return }
        drawing.write(
            text,
            at: CGPoint(x: center.x, y: center.y - Self.font.height / 2),
            in: Self.font,
            .dimmedInk,
            opacity: opacity,
            alignment: .center,
            haloWidth: 4
        )
    }
}
