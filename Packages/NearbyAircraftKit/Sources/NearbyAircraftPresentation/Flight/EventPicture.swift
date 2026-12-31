import Foundation
import NearbyAircraftCore

/// What the aircraft of an event have flown, from above and in the colors of their heights.
public struct EventPicture: Sendable, Equatable {
    public static let size = CGSize(width: 64, height: 64)
    public let drawing: LineDrawing

    struct Path {
        let type: ShortCode
        /// Of the last point.
        let heading: Degrees?
        /// The latest one is last.
        let points: [(position: Coordinate, altitude: Altitude)]
    }

    private static let margin = 9.0
    /// What the picture shows at least. Otherwise, a helicopter that stays in one place would seem to fly around.
    private static let minimumExtent: NauticalMiles = 0.8
    /// Each part of a path has one color. The older ones are fainter.
    private static let partCount = 10

    /// Returns `nil` if none of the paths is known any more.
    init?(of paths: [Path]) {
        let paths = paths.filter { $0.points.count > 1 }
        guard let center = paths.first?.points.last?.position else { return nil }
        let projection = LocalProjection(center: center)
        let lines = paths.map { path in path.points.map { projection.point(of: $0.position) } }
        let (xs, ys) = (lines.joined().map(\.x), lines.joined().map(\.y))
        let (left, right) = (xs.min() ?? 0, xs.max() ?? 0)
        let (bottom, top) = (ys.min() ?? 0, ys.max() ?? 0)
        let scale =
            (Self.size.width - 2 * Self.margin) / max(right - left, top - bottom, Self.minimumExtent)
        func place(_ point: LocalPoint) -> CGPoint {
            CGPoint(
                x: Self.size.width / 2 + scale * (point.x - (left + right) / 2),
                y: Self.size.height / 2 - scale * (point.y - (bottom + top) / 2)
            )
        }

        var drawing = LineDrawing()
        for (path, line) in zip(paths, lines) {
            let places = line.map(place)
            for part in 0..<Self.partCount {
                // Neighbors have a point in common.
                let start = part * (places.count - 1) / Self.partCount
                let end = (part + 1) * (places.count - 1) / Self.partCount
                guard end > start else { continue }
                drawing.add(
                    [.move(places[start])] + places[(start + 1)...end].map { .line($0) },
                    .line(width: 1.5),
                    .height(path.points[(start + end) / 2].altitude),
                    opacity: 0.25 + 0.75 * Double(part + 1) / Double(Self.partCount)
                )
            }
        }
        for (path, line) in zip(paths, lines) {
            guard let last = line.last, let altitude = path.points.last?.altitude else { continue }
            drawing.addAircraft(
                Atlas.bundled.aircraftType(path.type),
                heading: path.heading,
                at: place(last),
                size: 15,
                in: .height(altitude)
            )
        }
        self.drawing = drawing
    }
}

extension AppModel {
    /// Returns what the aircraft of an event have flown since it began, and a little of what was before. After half an hour, the
    /// app does not know it any more.
    public func picture(of event: SkyEvent) async -> EventPicture? {
        // It has a place and many aircraft that fly past it.
        guard event.kind != .interference else { return nil }
        let start = clock.timestamp(of: event.start.addingTimeInterval(-120))
        let end = event.isOver ? clock.timestamp(of: event.end) : clock.now
        var paths: [EventPicture.Path] = []
        for aircraft in event.aircraft.prefix(4) {
            let history = await core.history(of: aircraft.address).filter {
                (start...max(start, end)).contains($0.timestamp)
            }
            paths.append(
                EventPicture.Path(
                    type: aircraft.type,
                    heading: history.last?.heading,
                    points: history.map { ($0.position, $0.altitude) }
                )
            )
        }
        return EventPicture(of: paths)
    }
}
