import Foundation

/// The path of an aircraft, as far as it was received without interruption.
package struct RecordedPath: Sendable {
    package fileprivate(set) var type: ShortCode
    package let start: Date
    package fileprivate(set) var end: Date
    /// Relative to the center of the area. At least two.
    package fileprivate(set) var points: [LocalPoint]
    /// Of each point.
    package fileprivate(set) var altitudes: [Altitude]
    /// On average.
    package fileprivate(set) var groundSpeed: Knots = 0
}

extension RecordedPath {
    /// Joins the positions of each aircraft.
    struct Builder {
        private let projection: LocalProjection
        private var current: [AircraftAddress: RecordedPath] = [:]
        private var finished: [RecordedPath] = []

        /// After a longer gap, nobody knows where the aircraft was in the meantime.
        private static let maximumGap: Seconds = 150

        init(center: Coordinate) { projection = LocalProjection(center: center) }

        /// - Parameter position: Not older than the previous ones.
        mutating func add(_ position: RecordedPosition) {
            let (report, date) = (position.report, position.date)
            let point = projection.point(of: report.position)
            if let end = current[report.address]?.end, date.timeIntervalSince(end) <= Self.maximumGap {
                current[report.address]?.append(point, report.altitude, at: date, report.type)
            } else {
                finish(report.address)
                current[report.address] = RecordedPath(
                    type: report.type,
                    start: date,
                    end: date,
                    points: [point],
                    altitudes: [report.altitude]
                )
            }
        }

        private mutating func finish(_ address: AircraftAddress) {
            guard var path = current.removeValue(forKey: address), path.points.count > 1 else { return }
            let length = zip(path.points, path.points.dropFirst()).reduce(0) {
                $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y)
            }
            path.groundSpeed = length * 3600 / max(1, path.end.timeIntervalSince(path.start))
            finished.append(path)
        }

        /// Returns the paths in the order in which they start.
        consuming func paths() -> [RecordedPath] {
            for address in Array(current.keys) { finish(address) }
            return finished.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        }
    }

    fileprivate mutating func append(_ point: LocalPoint, _ altitude: Altitude, at date: Date, _ type: ShortCode) {
        points.append(point)
        altitudes.append(altitude)
        end = date
        if !type.isEmpty { self.type = type }
    }
}

extension RecordedPath {
    /// Returns what is inside of a circle around the center.
    func parts(within radius: NauticalMiles) -> [RecordedPath] {
        var parts: [RecordedPath] = []
        var continues = false
        for index in points.indices.dropLast() {
            let (start, end) = (points[index], points[index + 1])
            guard let range = LocalPoint.visibleRange(from: start, to: end, within: radius) else {
                continues = false
                continue
            }
            func point(at fraction: Double) -> LocalPoint {
                LocalPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
            }
            func altitude(at fraction: Double) -> Altitude {
                guard let start = altitudes[index].feet, let end = altitudes[index + 1].feet else {
                    return altitudes[fraction < 0.5 ? index : index + 1]
                }
                return .feet(start + (end - start) * fraction)
            }
            if !continues || range.lowerBound > 0 {
                var part = self
                (part.points, part.altitudes) = ([point(at: range.lowerBound)], [altitude(at: range.lowerBound)])
                parts.append(part)
            }
            parts[parts.count - 1].points.append(point(at: range.upperBound))
            parts[parts.count - 1].altitudes.append(altitude(at: range.upperBound))
            continues = range.upperBound == 1
        }
        return parts
    }
}

extension LocalPoint {
    /// Returns which part of a line is inside of a circle around the origin. 0 is its start and 1 its end.
    fileprivate static func visibleRange(
        from start: LocalPoint,
        to end: LocalPoint,
        within radius: NauticalMiles
    ) -> ClosedRange<Double>? {
        let (dx, dy) = (end.x - start.x, end.y - start.y)
        let squaredLength = dx * dx + dy * dy
        guard squaredLength > 0 else { return start.distance <= radius ? 0...1 : nil }
        // Where the line comes closest to the center, and how far that is from the edge.
        let middle = -(start.x * dx + start.y * dy) / squaredLength
        let squaredDistance = pow(start.x + middle * dx, 2) + pow(start.y + middle * dy, 2)
        guard squaredDistance <= radius * radius else { return nil }
        let half = ((radius * radius - squaredDistance) / squaredLength).squareRoot()
        guard middle - half <= 1, middle + half >= 0 else { return nil }
        return max(0, middle - half)...min(1, middle + half)
    }
}
