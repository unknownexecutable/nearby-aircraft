/// The recent path of an aircraft in the air, in a plane around its last position.
struct FlightPath: Sendable {
    struct Point: Sendable {
        let timestamp: Timestamp
        let position: LocalPoint
        let altitude: Feet
        /// `nil` if it is unknown, or meaningless because the aircraft hovers.
        let heading: Degrees?
    }

    /// The end of a path from a certain point on.
    struct Section: Sendable {
        let start: Timestamp
        let center: LocalPoint
        /// From the center to the farthest point.
        let radius: NauticalMiles
        let length: NauticalMiles
        let lowestAltitude: Feet
    }

    let projection: LocalProjection
    /// Oldest first, and at least two.
    let points: [Point]

    /// After a longer time without a position, nobody knows what the aircraft has done.
    private static let maximumGap: Seconds = 75

    /// Returns `nil` if the aircraft is on the ground or has only just been found.
    init?(_ history: [HistoryPoint]) {
        guard let last = history.last else { return nil }
        projection = LocalProjection(center: last.position)
        var points: [Point] = []
        for point in history.reversed() {
            guard let altitude = point.altitude.feet else { break }
            if let later = points.last, later.timestamp - point.timestamp > Self.maximumGap { break }
            points.append(
                Point(
                    timestamp: point.timestamp,
                    position: projection.point(of: point.position),
                    altitude: altitude,
                    heading: point.groundSpeed > 20 ? point.heading : nil
                )
            )
        }
        guard points.count > 1 else { return nil }
        self.points = points.reversed()
    }

    var end: Point { points[points.count - 1] }

    /// Returns the shortest section in which the aircraft has turned by an angle in one direction.
    ///
    /// - Parameters:
    ///   - duration: How long it may take.
    ///   - radius: How large it may be.
    func turn(of angle: Degrees, in duration: Seconds, within radius: NauticalMiles) -> Section? {
        var turn = 0.0
        var laterHeading: Degrees?
        for (index, point) in points.enumerated().reversed() {
            guard end.timestamp - point.timestamp <= duration else { return nil }
            guard let heading = point.heading else { continue }
            if let laterHeading { turn += signedDegrees(laterHeading - heading) }
            laterHeading = heading
            if abs(turn) >= angle {
                let section = section(from: index)
                return section.radius <= radius ? section : nil
            }
        }
        return nil
    }

    /// Returns the section since the arrival at a place that the aircraft has not left for a while.
    func stay(within radius: NauticalMiles, for duration: Seconds) -> Section? {
        guard let first = points.lastIndex(where: { end.timestamp - $0.timestamp >= duration }) else { return nil }
        let recent = section(from: first)
        guard recent.radius <= radius else { return nil }
        // It may leave for a moment.
        let arrival = points[..<first].lastIndex { $0.position.distance(to: recent.center) > 2 * radius } ?? -1
        return section(from: arrival + 1)
    }

    private func section(from index: Int) -> Section {
        let points = points[index...]
        let count = Double(points.count)
        let center = LocalPoint(
            x: points.reduce(0) { $0 + $1.position.x } / count,
            y: points.reduce(0) { $0 + $1.position.y } / count
        )
        return Section(
            start: points[index].timestamp,
            center: center,
            radius: points.map { $0.position.distance(to: center) }.max() ?? 0,
            length: zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.position.distance(to: $1.1.position) },
            lowestAltitude: points.map(\.altitude).min() ?? 0
        )
    }
}
