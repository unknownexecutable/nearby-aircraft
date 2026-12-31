import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Recorded path")
struct RecordedPathTests {
    private static let start = Date(timeIntervalSince1970: 1_798_315_200)

    /// An aircraft that flies a mile to the north every 30 seconds.
    private func position(
        _ index: Int,
        of address: AircraftAddress = .test,
        type: ShortCode = "B738",
        delay: Seconds = 0
    ) -> RecordedPosition {
        let report = PositionReport.test(
            address,
            at: Coordinate(clampingLatitude: 34 + Double(index) / 60, longitude: -118)
        ) { $0.type = type }
        return RecordedPosition(Track(report), date: Self.start + 30 * Double(index) + delay)
    }

    private func paths(through positions: [RecordedPosition]) -> [RecordedPath] {
        var builder = RecordedPath.Builder(center: Coordinate(clampingLatitude: 34, longitude: -118))
        for position in positions { builder.add(position) }
        return builder.paths()
    }

    @Test("joins the positions of an aircraft")
    func joinsPositions() throws {
        let paths = paths(through: (0...10).map { position($0) })
        #expect(paths.count == 1)
        let path = try #require(paths.first)
        #expect(path.points.count == 11)
        #expect(abs(path.points[10].x) < 0.001)
        #expect(abs(path.points[10].y - 10) < 0.01)
        #expect(path.start == Self.start)
        #expect(path.end == Self.start + 300)
        #expect(abs(path.groundSpeed - 120) < 0.1)
    }

    @Test("ends where the aircraft was not received for some time")
    func endsAtGap() {
        let paths = paths(through: (0...5).map { position($0) } + (6...10).map { position($0, delay: 121) })
        #expect(paths.map(\.points.count) == [6, 5])
        #expect(
            self.paths(through: (0...5).map { position($0) } + [position(6, delay: 120)]).map(\.points.count) == [7]
        )
    }

    @Test("separates the aircraft, the first one of the day first")
    func separatesAircraft() {
        let other = AircraftAddress(rawValue: 7)
        let positions = (0...3).flatMap { [position($0, delay: 1), position($0, of: other, type: "B52", delay: 0)] }
        #expect(paths(through: positions.sorted { $0.date < $1.date }).map(\.type) == ["B52", "B738"])
    }

    @Test("learns the type later, and does not forget it")
    func learnsType() {
        let types: [ShortCode] = [.empty, "C17", .empty]
        #expect(paths(through: types.indices.map { position($0, type: types[$0]) }).map(\.type) == ["C17"])
    }

    @Test("needs more than one position")
    func needsTwoPositions() { #expect(paths(through: [position(0)]).isEmpty) }

    // MARK: Parts

    /// Returns the parts of a way through some points that are at most 10 miles away from the center.
    private func parts(_ points: [(x: Double, y: Double)]) -> [[LocalPoint]] {
        let center = Coordinate(clampingLatitude: 34, longitude: -118)
        var builder = RecordedPath.Builder(center: center)
        for (index, point) in points.enumerated() {
            let position = LocalProjection(center: center).coordinate(of: LocalPoint(x: point.x, y: point.y))
            builder.add(RecordedPosition(Track(.test(at: position)), date: Self.start + 30 * Double(index)))
        }
        return builder.paths().flatMap { $0.parts(within: 10) }.map(\.points)
    }

    private func expect(_ point: LocalPoint, at x: Double, _ y: Double) {
        #expect(hypot(point.x - x, point.y - y) < 0.01, "\(point)")
    }

    @Test("ends at the edge of a circle, and begins again where the aircraft comes back")
    func clipsToCircle() throws {
        let parts = parts([(0, 0), (8, 0), (12, 0), (12, 6), (0, 6), (-3, 6)])
        try #require(parts.map(\.count) == [3, 3])
        expect(parts[0][2], at: 10, 0)
        expect(parts[1][0], at: 8, 6)
        expect(parts[1][2], at: -3, 6)
    }

    @Test("is also visible if it only crosses the circle between two positions")
    func findsCrossing() throws {
        let parts = parts([(-20, 6), (20, 6)])
        try #require(parts.map(\.count) == [2])
        expect(parts[0][0], at: -8, 6)
        expect(parts[0][1], at: 8, 6)
        #expect(self.parts([(-20, 11), (20, 11)]).isEmpty)
        #expect(self.parts([(11, 0), (20, 0)]).isEmpty)
    }

    @Test("remains the same inside of the circle, also while the aircraft stands")
    func keepsInside() {
        #expect(parts([(1, 1), (1, 1), (2, 2)]).map(\.count) == [3])
        #expect(parts([(12, 1), (12, 1), (12, 2)]).isEmpty)
    }
}

@Suite("Daily traffic")
struct DailyTrafficTests {
    @Test("contains only what the app has received wherever the user is, and does not tell where that is")
    func hidesUser() throws {
        var random = SeededGenerator(seed: 4)
        for _ in 0..<10_000 {
            let user = Coordinate(
                clampingLatitude: .random(in: -80...80, using: &random),
                longitude: .random(in: -180...180, using: &random)
            )
            for radius in [10, 25] as [NauticalMiles] {
                let area = try #require(DailyTraffic.area(around: user, radius: radius))
                // The servers only get to know a rounded place.
                let received = user.rounded(stepsPerDegree: 100)
                #expect(area.center.distance(to: received) + area.radius <= radius)
            }
        }
        // They live a mile from each other.
        let users = [
            Coordinate(clampingLatitude: 37.77, longitude: -122.42), .init(clampingLatitude: 37.78, longitude: -122.4),
        ]
        #expect(Set(users.map { DailyTraffic.area(around: $0, radius: 25) }).count == 1)
        #expect(DailyTraffic.area(around: users[0], radius: 5) == nil)
    }
}
