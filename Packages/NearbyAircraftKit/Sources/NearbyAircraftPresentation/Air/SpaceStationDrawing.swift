import Foundation
import NearbyAircraftCore

/// The way of the Space Station across the sky over the user.
public struct SpaceStationDrawing: Sendable, Equatable {
    public static let size = CGSize(width: 340, height: 340)
    public let drawing: LineDrawing

    private static let map = SkyMap(center: CGPoint(x: size.width / 2, y: size.height / 2), radius: 140)

    /// - Parameter date: The station is where it is at this time. Before the pass, it is where it will appear.
    public init(of pass: SpaceStationPass, at date: Date) {
        var drawing = LineDrawing()
        Self.map.draw(in: &drawing, font: StrokeFont(height: 12, lineWidth: 1.6))
        // The station flies through the shadow of the Earth there, for example.
        for points in [pass.hiddenStart + [pass.start], [pass.end] + pass.hiddenEnd] where points.count > 1 {
            drawing.add(Self.line(through: Self.places(of: points)), .dashedLine, .flash, opacity: 0.8)
        }
        let places = Self.places(of: pass.points)
        let way = Self.line(through: places)
        // The wide lines are the glow of the thin one.
        for (width, opacity) in [(16.0, 0.07), (8, 0.14), (2, 0.9)] {
            drawing.add(way, .line(width: width), .flash, opacity: opacity)
        }
        for place in Self.minutes(of: pass) {
            drawing.add(.circle(around: place, radius: 2.4), .silhouette, .flash)
        }
        let (last, end) = (places[places.count - 2], places[places.count - 1])
        drawing.add(Self.arrow(from: last, to: end), .line(width: 2), .flash)

        let (place, heading) = Self.position(on: pass, at: date)
        for (radius, opacity) in [(26.0, 0.1), (17, 0.16)] {
            drawing.add(.circle(around: place, radius: radius), .silhouette, .flash, opacity: opacity)
        }
        drawing.add(Self.station, rotatedBy: heading, around: place)
        self.drawing = drawing
    }

    /// Returns when the station is closest to a point in the drawing.
    public static func date(on pass: SpaceStationPass, closestTo point: CGPoint) -> Date {
        let places = places(of: pass.points)
        var best = (distance: Double.infinity, date: pass.start.date)
        for index in places.indices.dropLast() {
            let (start, end) = (places[index], places[index + 1])
            let (dx, dy) = (Double(end.x - start.x), Double(end.y - start.y))
            let (x, y) = (Double(point.x - start.x), Double(point.y - start.y))
            let fraction = ((x * dx + y * dy) / max(dx * dx + dy * dy, 0.001)).clamped(to: 0...1)
            let distance = hypot(x - fraction * dx, y - fraction * dy)
            guard distance < best.distance else { continue }
            let (from, to) = (pass.points[index].date, pass.points[index + 1].date)
            best = (distance, from + fraction * to.timeIntervalSince(from))
        }
        return best.date
    }

    private static func places(of points: [SpaceStationPass.Point]) -> [CGPoint] {
        points.map { map.place(toward: $0.azimuth, at: $0.elevation) }
    }

    private static func line(through places: [CGPoint]) -> [LineDrawing.Element] {
        places.enumerated().map { index, place in index == 0 ? .move(place) : .line(place) }
    }

    /// Where the station is one, two, three and more minutes after it has appeared.
    private static func minutes(of pass: SpaceStationPass) -> [CGPoint] {
        let duration = pass.end.date.timeIntervalSince(pass.start.date)
        return stride(from: 0, to: duration, by: 60).map { position(on: pass, at: pass.start.date + $0).place }
    }

    /// - Returns: The heading is the direction in the drawing, where 0 is up.
    private static func position(on pass: SpaceStationPass, at date: Date) -> (place: CGPoint, heading: Degrees) {
        let places = places(of: pass.points)
        let index = min(pass.points.lastIndex { $0.date <= date } ?? 0, places.count - 2)
        let (start, end) = (places[index], places[index + 1])
        let (from, to) = (pass.points[index].date, pass.points[index + 1].date)
        let fraction = (date.timeIntervalSince(from) / to.timeIntervalSince(from)).clamped(to: 0...1)
        let place = CGPoint(x: start.x + fraction * (end.x - start.x), y: start.y + fraction * (end.y - start.y))
        return (place, atan2(end.x - start.x, start.y - end.y) / radiansPerDegree)
    }

    private static func arrow(from start: CGPoint, to end: CGPoint) -> [LineDrawing.Element] {
        let angle = atan2(end.y - start.y, end.x - start.x)
        func side(_ turn: Double) -> CGPoint {
            CGPoint(x: end.x + 11 * cos(angle + turn), y: end.y + 11 * sin(angle + turn))
        }
        return [.move(side(2.6)), .line(end), .line(side(-2.6))]
    }

    /// The truss with four pairs of solar panels, and the modules in the middle. It flies upward, with the truss across.
    private static let station: LineDrawing = {
        var drawing = LineDrawing()
        for x in [-16.0, -10.5, 10.5, 16] {
            for y in [-10.0, 2] {
                let panel = CGRect(x: x - 2, y: y, width: 4, height: 8)
                drawing.add(.rectangle(panel), .area, .background)
                drawing.add(.rectangle(panel), .area, .evening(0.1), opacity: 0.55)
                drawing.add(.rectangle(panel), .line(width: 0.9), .evening(0.1))
            }
        }
        drawing.add(.line(from: CGPoint(x: -18, y: 0), to: CGPoint(x: 18, y: 0)), .line(width: 1.8), .ink)
        drawing.add(.roundedRectangle(CGRect(x: -2.2, y: -8, width: 4.4, height: 16), radius: 2), .silhouette, .ink)
        drawing.add(.line(from: CGPoint(x: -5, y: -4), to: CGPoint(x: 5, y: -4)), .line(width: 2.6), .ink)
        return drawing
    }()
}
