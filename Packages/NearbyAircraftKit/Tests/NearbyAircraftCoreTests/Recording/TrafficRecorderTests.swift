import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Traffic recorder")
struct TrafficRecorderTests {
    private static let center = Coordinate(clampingLatitude: 34.18, longitude: -118.33)
    private let viewport = MapViewport(around: center, radius: 200, size: CGSize(width: 400, height: 400))

    private let simulation: Simulation
    private let folder: TemporaryFolder
    private let tracks = TrackStore()
    private let recordedHours = Locked(24)
    private let errors = Locked<[String]>([])
    private let database: Database
    private let recorder: TrafficRecorder

    init(seed: UInt64 = 1) throws {
        simulation = Simulation(seed: seed)
        folder = try TemporaryFolder()
        database = Database(
            path: folder.path("recording.sqlite"),
            schema: [TrafficRecorder.schema],
            executor: simulation.environment.executor
        )
        let environment = CoreEnvironment(
            clock: simulation.clock,
            timeZone: .losAngeles,
            executor: simulation.environment.executor
        ) { [errors] message in errors.withLock { $0.append(message) } }
        recorder = TrafficRecorder(
            database: database,
            tracks: tracks,
            environment: environment
        ) { [recordedHours] in recordedHours.value }
    }

    /// Receives the traffic of a sky every 5 seconds.
    private func receive(_ sky: SimulatedSky, for duration: Seconds) throws {
        let clock = simulation.environment.clock
        try simulation.run { [tracks] in
            for _ in stride(from: 0, through: duration, by: 5) {
                try await clock.sleep(for: 5)
                let reports = sky.positions(at: clock.date).map { $0.report(timestamp: clock.now) }
                await tracks.ingest(TrafficScan(provider: .adsbLol, timestamp: clock.now, reports: reports))
            }
        }
    }

    private func record(_ sky: SimulatedSky, for duration: Seconds) throws {
        let task = simulation.environment.startTask { [recorder] in await recorder.run() }
        try receive(sky, for: duration)
        task.cancel()
        try simulation.run { await task.value }
    }

    private func periods() throws -> [RecordedPeriod] {
        try simulation.run { [recorder] in try await recorder.periods() }
    }

    private func recording(of period: ClosedRange<Date>) throws -> TrafficRecording {
        try simulation.run { [recorder, viewport] in try await recorder.recording(of: period, on: viewport) }
    }

    /// Fills the disk, or empties it again.
    private func limitDatabase(toPages count: Int) throws {
        try simulation.run { [database] in
            await database.resume()
            _ = try await database.read { try $0.query("PRAGMA max_page_count = \(count)") { $0.integer(0) } }
        }
    }

    private var positionCount: Int {
        get throws {
            try simulation.run { [database] in
                try await database.read { try $0.query("SELECT count(*) FROM recorded_position") { $0.integer(0) }[0] }
            }
        }
    }

    // MARK: Recording and playing

    @Test("shows every aircraft where it was, with a fraction of the positions")
    func reproducesTraffic() throws {
        let sky = SimulatedSky(count: 200, around: Self.center, radius: 60, seed: 12)
        let start = simulation.clock.date + 5
        // The simulated sky starts over after 10 minutes.
        try record(sky, for: 580)
        #expect(try positionCount < 200 * 116 * 3 / 10)

        let recording = try recording(of: start...(start + 580))
        #expect(recording.aircraft.count == 200)
        var position = LargestDifference()
        var heading = LargestDifference()
        var random = SeededGenerator(seed: 73)
        for _ in 0..<200 {
            // The user can move to any time, forwards and backwards.
            let date = start + .random(in: 0...580, using: &random)
            let actual = Dictionary(uniqueKeysWithValues: sky.positions(at: date).map { ($0.aircraft.address, $0) })
            for aircraft in recording.aircraft {
                let expected = try #require(actual[aircraft.id])
                let point = try #require(aircraft.point(at: date), "\(aircraft.id)")
                let expectedPoint = viewport.projection.point(of: expected.coordinate)
                position.add(point.position.x, expectedPoint.x, "\(aircraft.id)")
                position.add(point.position.y, expectedPoint.y, "\(aircraft.id)")
                heading.add(signedDegrees(point.heading - expected.heading), 0, "\(aircraft.id)")
            }
        }
        #expect(position.value < 0.1, "miles: \(position)")
        #expect(heading.value < 5, "degrees: \(heading)")
    }

    @Test("returns the paths around a place, until the last minute")
    func returnsPaths() throws {
        let sky = SimulatedSky(count: 100, around: Self.center, radius: 60, seed: 12)
        let start = simulation.clock.date
        try record(sky, for: 300)
        let paths = try simulation.run { [recorder] in
            let area = CoverageArea(center: Self.center, radius: 20)
            return try await recorder.paths(in: start...(start + 600), around: area)
        }
        let visibleCount = sky.aircraft.count { aircraft in
            stride(from: 5.0, through: 300, by: 5).contains { elapsed in
                Self.center.distance(to: aircraft.position(after: elapsed).coordinate) < 20
            }
        }
        #expect(visibleCount > 10)
        // A little more, because the paths do not end at the edge.
        #expect((visibleCount...70).contains(paths.count))
        #expect(paths.count { $0.end >= start + 300 } > 10)
        #expect(paths.map(\.start) == paths.map(\.start).sorted())
    }

    @Test("knows the names and types of the aircraft")
    func recordsIdentity() throws {
        let sky = SimulatedSky(count: 20, around: Self.center, radius: 60, seed: 12)
        let start = simulation.clock.date
        try record(sky, for: 30)
        for aircraft in try recording(of: start...(start + 60)).aircraft {
            let original = try #require(sky.aircraft.first { $0.address == aircraft.id })
            #expect(aircraft.track.callsign == original.callsign)
            #expect(aircraft.track.registration == original.registration)
            #expect(aircraft.track.type == original.type)
            #expect(aircraft.track.isMilitary == original.isMilitary)
            #expect(aircraft.track.squawk == original.squawk)
            #expect(aircraft.track.altitude.isGround == original.isOnGround)
        }
    }

    @Test("stores an unknown value as unknown", arguments: [Altitude.unknown, .ground, .feet(12_300)])
    func storesUnknownValues(altitude: Altitude) throws {
        let complete = PositionReport.test {
            ($0.altitude, $0.groundSpeed, $0.heading, $0.squawk) = (altitude, 123, 45, .emergency)
        }
        let incomplete = PositionReport.test(AircraftAddress(rawValue: 2)) {
            ($0.altitude, $0.groundSpeed, $0.heading) = (altitude, 0, nil)
        }
        let positions = try simulation.run { [database] in
            try await database.write { connection in
                for report in [complete, incomplete] {
                    try RecordedPosition(Track(report), date: .now).insert(into: connection)
                }
                let sql = "SELECT * FROM recorded_position ORDER BY address DESC"
                return try connection.query(sql, row: RecordedPosition.init)
            }
        }
        #expect(positions.map(\.report.altitude) == [altitude, altitude])
        #expect(positions.map(\.report.groundSpeed) == [123, 0])
        #expect(positions.map(\.report.heading) == [45, nil])
        #expect(positions.map(\.report.squawk) == [.emergency, nil])
    }

    @Test("contains only aircraft that were on the map, which can be moved a little")
    func limitsArea() throws {
        let start = simulation.clock.date
        try record(SimulatedSky(count: 300, around: Self.center, radius: 900, seed: 12), for: 30)
        let recording = try recording(of: start...(start + 60))
        #expect((10..<100).contains(recording.aircraft.count))
        #expect(recording.covers(viewport.panned(by: CGSize(width: 90, height: 0))))
        #expect(!recording.covers(viewport.panned(by: CGSize(width: 110, height: 0))))
    }

    @Test("ends early if there are too many positions for the memory")
    func limitsPlayback() throws {
        let start = simulation.clock.date
        try record(SimulatedSky(count: 50, around: Self.center, radius: 60, seed: 12), for: 300)
        let recording = try simulation.run { [recorder, viewport] in
            try await recorder.recording(of: start...(start + 300), on: viewport, maximumCount: 200)
        }
        #expect(recording.period.lowerBound == start)
        #expect((10..<200).contains(recording.period.upperBound.timeIntervalSince(start)))
        #expect(recording.aircraft.count == 50)
    }

    @Test("loses its oldest part when it needs too much space")
    func limitsSize() throws {
        let recorder = TrafficRecorder(
            database: database,
            tracks: tracks,
            environment: simulation.environment,
            maximumSize: 300_000
        ) { 24 }
        let start = simulation.clock.date
        let task = simulation.environment.startTask { await recorder.run() }
        let sky = SimulatedSky(count: 100, around: Self.center, radius: 60, seed: 12)
        for _ in 0..<12 {
            try receive(sky, for: 600)
            let size = try simulation.run { [database] in try await database.read { try $0.usedSize } }
            #expect(size < 400_000)
        }
        let period = try #require(periods().first)
        #expect(period.start > start + 1200)
        #expect(period.end > simulation.clock.date - 40)
        task.cancel()
        try simulation.run { await task.value }
    }

    // MARK: Periods

    @Test("continues a period after a short interruption, and begins another one after a long one")
    func dividesPeriods() throws {
        let sky = SimulatedSky(count: 5, around: Self.center, radius: 60, seed: 12)
        let start = simulation.clock.date
        try record(sky, for: 60)
        try simulation.advance(by: 100)
        try record(sky, for: 60)
        try simulation.advance(by: 200)
        try record(sky, for: 60)
        let periods = try periods()
        #expect(periods.count == 2)
        #expect(abs(periods[0].start.timeIntervalSince(start) - 5) < 1)
        #expect(abs(periods[0].end.timeIntervalSince(start) - 230) < 5)
        #expect(simulation.clock.date.timeIntervalSince(periods[1].end) < 5)
    }

    @Test("continues with a single period when the user sets the clock back", arguments: [300, 5000] as [Seconds])
    func survivesClockChange(offset: Seconds) throws {
        let sky = SimulatedSky(count: 5, around: Self.center, radius: 60, seed: 12)
        recordedHours.withLock { $0 = 2 }
        try record(sky, for: 600)
        simulation.clock.error = -offset
        try record(sky, for: 600)
        let periods = try periods()
        #expect(periods.count == (offset > 1200 ? 2 : 1))
        let first = try #require(periods.first)
        #expect(abs(first.end.timeIntervalSince(first.start) - (offset > 1200 ? 600 : 900)) < 40)

        // Deleting the old part must not fail either, wherever it ends.
        for _ in 0..<8 {
            try simulation.advance(by: 1000)
            try record(sky, for: 30)
        }
        #expect(errors.value.isEmpty)
        #expect(try #require(self.periods().first).start > simulation.clock.date - 7300)
    }

    @Test("is deleted when it is older than the user wants")
    func deletesOldPositions() throws {
        let sky = SimulatedSky(count: 5, around: Self.center, radius: 60, seed: 12)
        recordedHours.withLock { $0 = 1 }
        try record(sky, for: 600)
        try simulation.advance(by: 3300)
        try record(sky, for: 60)
        let periods = try periods()
        #expect(periods.count == 2)
        let oldestDate = simulation.clock.date - 3600
        #expect(abs(periods[0].start.timeIntervalSince(oldestDate)) < 5)
        #expect(try recording(of: oldestDate - 600...oldestDate - 160).aircraft.isEmpty)
    }

    @Test("is erased at once when the user asks for it or turns the recording off")
    func erases() throws {
        let sky = SimulatedSky(count: 5, around: Self.center, radius: 60, seed: 12)
        try record(sky, for: 60)
        try simulation.run { [recorder] in try await recorder.erase() }
        #expect(try periods().isEmpty)
        #expect(try positionCount == 0)

        try record(sky, for: 60)
        #expect(try periods().count == 1)
        recordedHours.withLock { $0 = 0 }
        try record(sky, for: 60)
        #expect(try periods().isEmpty)
        #expect(try positionCount == 0)
    }

    @Test("does not get back what the user erases while a write fails", arguments: 1...30 as ClosedRange<UInt64>)
    func staysErased(seed: UInt64) throws {
        let other = try Self(seed: seed)
        try other.limitDatabase(toPages: 5)
        let task = other.simulation.environment.startTask { await other.recorder.run() }
        try other.receive(SimulatedSky(count: 200, around: Self.center, radius: 60, seed: 12), for: 15)
        // The recorder writes what is left before, during or after the deletion.
        task.cancel()
        try other.simulation.run {
            for _ in 0..<2 { _ = try await other.recorder.periods() }
            try await other.recorder.erase()
            await task.value
        }
        try other.limitDatabase(toPages: 1000)
        try other.record(SimulatedSky(aircraft: []), for: 60)
        #expect(try other.positionCount == 0)
    }

    @Test("contains the last minute even while it is still being recorded")
    func showsPresent() throws {
        let clock = simulation.environment.clock
        let sky = SimulatedSky(count: 5, around: Self.center, radius: 60, seed: 12)
        let start = clock.date
        let task = simulation.environment.startTask { [recorder] in await recorder.run() }
        try receive(sky, for: 15)
        let recording = try recording(of: start...clock.date)
        #expect(recording.aircraft.count == 5)
        #expect(recording.aircraft.allSatisfy { $0.point(at: clock.date) != nil })
        task.cancel()
        try simulation.run { await task.value }
    }
}
