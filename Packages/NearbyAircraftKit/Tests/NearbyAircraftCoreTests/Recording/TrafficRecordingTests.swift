import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Traffic recording")
struct TrafficRecordingTests {
    private static let center = Coordinate(clampingLatitude: 34.18, longitude: -118.33)
    private let start = Date(timeIntervalSince1970: 1_798_315_200)

    private func position(
        after elapsed: Seconds,
        at point: LocalPoint,
        heading: Degrees = 90,
        altitude: Altitude = .feet(10_000)
    ) -> RecordedPosition {
        let coordinate = LocalProjection(center: Self.center).coordinate(of: point)
        let report = PositionReport.test(at: coordinate) {
            $0.groundSpeed = 360
            $0.heading = heading
            $0.altitude = altitude
        }
        return RecordedPosition(Track(report), date: start + elapsed)
    }

    private func recording(_ positions: [RecordedPosition], duration: Seconds) -> TrafficRecording {
        var builder = TrafficRecording.Builder(
            bounds: BoundingBox(around: Self.center, radius: 300),
            projection: MercatorProjection(center: Self.center)
        )
        for position in positions { builder.add(position) }
        return builder.recording(of: start...(start + duration))
    }

    @Test("shows a turn where it was, not on the way to it")
    func reproducesTurn() throws {
        let speed = 360.0 / 3600
        let startOfTurn = 77.0
        // Flies east, then turns left by 90 degrees within 30 seconds, and continues north.
        func path(after elapsed: Seconds) -> (point: LocalPoint, heading: Degrees) {
            let turnedDegrees = ((elapsed - startOfTurn) * 3).clamped(to: 0...90)
            let angle = turnedDegrees * radiansPerDegree
            let radius = speed / (3 * radiansPerDegree)
            let point = LocalPoint(
                x: speed * min(elapsed, startOfTurn) + radius * sin(angle),
                y: radius * (1 - cos(angle)) + speed * max(0, elapsed - startOfTurn - 30)
            )
            return (point, 90 - turnedDegrees)
        }
        func position(after elapsed: Seconds) -> RecordedPosition {
            let (point, heading) = path(after: elapsed)
            return self.position(after: elapsed, at: point, heading: heading)
        }
        var selection = PositionSelection(position(after: 0))
        var positions = [position(after: 0)]
        for elapsed in stride(from: 5.0, through: 170, by: 5) { positions += selection.add(position(after: elapsed)) }
        if let last = selection.finish() { positions.append(last) }
        #expect(positions.count < 14)

        let aircraft = try #require(recording(positions, duration: 170).aircraft.first)
        for elapsed in stride(from: 0.0, through: 170, by: 0.5) {
            let point = try #require(aircraft.point(at: start + elapsed)).position
            let expected = path(after: elapsed).point
            #expect(hypot(point.x - expected.x, point.y - expected.y) < 0.06, "\(elapsed) seconds")
        }
    }

    @Test("does not show an aircraft while it was not received")
    func respectsGaps() throws {
        let positions = [(20.0, 0.0), (60, 4), (400, 38), (440, 42)].map { elapsed, distance in
            position(after: elapsed, at: LocalPoint(x: distance, y: 0))
        }
        let recording = recording(positions, duration: 600)
        let aircraft = try #require(recording.aircraft.first)
        for elapsed in [20.0, 40, 60, 67, 420, 30] {
            #expect(aircraft.point(at: start + elapsed) != nil, "\(elapsed) seconds")
        }
        for elapsed in [10.0, 80, 390, 500] {
            #expect(aircraft.point(at: start + elapsed) == nil, "\(elapsed) seconds")
        }
        #expect(abs(try #require(aircraft.point(at: start + 40)).position.x - 2) < 0.01)
    }

    @Test("does not show a flight between two positions that are too far apart")
    func respectsJumps() throws {
        let positions = [(0.0, 0.0), (40, 4), (60, 200), (100, 204)].map { elapsed, distance in
            position(after: elapsed, at: LocalPoint(x: distance, y: 0))
        }
        let aircraft = try #require(recording(positions, duration: 100).aircraft.first)
        for elapsed in stride(from: 0.0, through: 100, by: 0.5) {
            let x = aircraft.point(at: start + elapsed)?.position.x
            #expect((x == nil) == (elapsed > 48 && elapsed < 60), "\(elapsed) seconds")
            #expect(x ?? 0 < 4.1 || x ?? 0 > 199, "\(elapsed) seconds")
        }
    }

    @Test(
        "shows a slow aircraft between two positions that are up to twelve miles apart",
        arguments: [(11, true), (13, false)]
    )
    func toleratesInaccurateSpeed(distance: NauticalMiles, isShown: Bool) throws {
        let positions = [(0.0, 0.0), (60, distance)].map { elapsed, x in
            var report = position(after: elapsed, at: LocalPoint(x: x, y: 0)).report
            report.groundSpeed = 20
            return RecordedPosition(Track(report), date: start + elapsed)
        }
        let aircraft = try #require(recording(positions, duration: 60).aircraft.first)
        #expect((aircraft.point(at: start + 30) != nil) == isShown)
    }

    @Test("is filtered by the altitude at each moment, not by the latest one")
    func appliesFilter() {
        let altitudes: [Altitude] = [.ground, .feet(1000), .feet(3000)]
        let recording = recording(
            altitudes.enumerated().map { index, altitude in
                position(after: Double(index) * 60, at: LocalPoint(x: Double(index) * 6, y: 0), altitude: altitude)
            },
            duration: 120
        )
        func isShown(after elapsed: Seconds, _ selection: TrafficSelection) -> Bool {
            !recording.traffic(at: start + elapsed, selection).isEmpty
        }
        var selection = TrafficSelection()
        #expect(!isShown(after: 0, selection))
        #expect(isShown(after: 60, selection))
        selection.includesGroundTraffic = true
        #expect(isShown(after: 0, selection))
        selection.filter.maximumAltitude = 2000
        #expect(isShown(after: 60, selection))
        #expect(!isShown(after: 120, selection))
        selection.pinnedAircraft = [.test]
        #expect(isShown(after: 120, selection))
    }

    @Test("shows as many aircraft as the live map, the most important ones at the end")
    func limitsCount() throws {
        let types: [ShortCode] = ["C172", "B738", "A388"]
        let positions = (1...2400 as ClosedRange<UInt32>).map { number in
            let report = PositionReport.test(AircraftAddress(rawValue: number), at: Self.center) {
                $0.type = types[Int(number) % 3]
            }
            return RecordedPosition(Track(report), date: start)
        }
        let recording = recording(positions, duration: 1)
        var selection = TrafficSelection()
        let traffic = recording.traffic(at: start, selection).map(\.track)
        #expect(traffic.count == Decluttering.maximumCount)
        #expect(traffic.prefix(700).allSatisfy { $0.type == "B738" })
        #expect(traffic.suffix(800).allSatisfy { $0.type == "A388" })
        let smallAircraft = try #require(recording.aircraft.first { $0.track.type == "C172" }).id
        selection.pinnedAircraft = [smallAircraft]
        #expect(recording.traffic(at: start, selection).contains { $0.track.address == smallAircraft })
    }

    @Test("can be empty")
    func handlesNoTraffic() { #expect(recording([], duration: 0).aircraft.isEmpty) }
}
