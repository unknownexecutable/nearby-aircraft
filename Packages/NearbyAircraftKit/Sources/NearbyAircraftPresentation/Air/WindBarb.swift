import Foundation
import NearbyAircraftCore

/// The symbol of meteorologists for the wind. The staff points to where the wind comes from. A triangle on it stands for 50
/// knots, a long line for 10 and a short one for 5.
struct WindBarb {
    let lines: [LineDrawing.Element]
    let triangles: [LineDrawing.Element]

    /// - Parameter isNorthern: South of the equator, the lines are on the other side.
    init(_ wind: UpperAir.Wind, at station: CGPoint, length: Double, isNorthern: Bool = true) {
        let angle = wind.direction * radiansPerDegree
        let (staff, side) = ((x: sin(angle), y: -cos(angle)), isNorthern ? 1.0 : -1)
        // The lines lean away from the station.
        func point(_ distance: Double, _ offset: Double) -> CGPoint {
            CGPoint(
                x: station.x + staff.x * (distance + 0.35 * offset) - staff.y * offset * side,
                y: station.y + staff.y * (distance + 0.35 * offset) + staff.x * offset * side
            )
        }
        var lines = [LineDrawing.Element].line(from: station, to: point(length, 0))
        var triangles: [LineDrawing.Element] = []
        let (spacing, width) = (0.13 * length, 0.42 * length)
        var remaining = Int((wind.speed / 5).rounded()) * 5
        var distance = length
        while remaining >= 50 {
            triangles += [
                .move(point(distance, 0)), .line(point(distance - spacing, width)),
                .line(point(distance - 1.5 * spacing, 0)),
                .close,
            ]
            distance -= 1.9 * spacing
            remaining -= 50
        }
        while remaining >= 10 {
            lines += [LineDrawing.Element].line(from: point(distance, 0), to: point(distance, width))
            distance -= spacing
            remaining -= 10
        }
        // A single short line is not at the end of the staff, where it would look like a long one.
        if distance == length { distance -= spacing }
        if remaining >= 5 {
            lines += [LineDrawing.Element].line(from: point(distance, 0), to: point(distance, width / 2))
        }
        (self.lines, self.triangles) = (lines, triangles)
    }
}
