import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation
@testable import NearbyAircraftTestKit

/// Measures the work for 5,000 aircraft, of which 1,000 are on the map, and for the whole world. The limits leave room for
/// slower computers.
///
/// `BENCHMARK=1 swift test -c release -Xswiftc -enable-testing --filter Benchmarks`
@Suite("Benchmarks", .serialized, .enabled(if: ProcessInfo.processInfo.environment["BENCHMARK"] != nil))
struct Benchmarks {
    private let center = Coordinate(clampingLatitude: 40.7, longitude: -74)
    private let viewport: MapViewport
    private let sky: SimulatedSky
    private let snapshot: TrackSnapshot

    init() {
        viewport = MapViewport(around: center, radius: 200, size: CGSize(width: 440, height: 956))
        sky = SimulatedSky(count: 5000, around: center, radius: 700, seed: 1)
        let positions = sky.positions(at: Date(timeIntervalSince1970: 0))
        snapshot = TrackSnapshot(of: positions.map { $0.report(timestamp: .zero) })
    }

    /// Prints the median duration.
    private func measure(
        _ name: String,
        limit: Duration,
        runCount: Int = 20,
        _ operation: () async throws -> Void
    ) async throws {
        let clock = ContinuousClock()
        var durations: [Duration] = []
        for _ in 0..<runCount {
            let start = clock.now
            try await operation()
            durations.append(start.duration(to: clock.now))
        }
        let median = durations.sorted()[durations.count / 2]
        print("\(name): \(median.formatted(.units(allowed: [.microseconds])))")
        #expect(median < limit, "\(name)")
    }

    @Test("A response with 1,000 aircraft")
    func decode() async throws {
        let entries = sky.positions(at: Date(timeIntervalSince1970: 0)).prefix(1000).map {
            JSON.object($0.readsbEntry())
        }
        let body = JSON.object(["now": 0, "ac": .array(entries)]).data
        try await measure("Decode \(body.count / 1024) KB", limit: .milliseconds(100)) {
            let list = try JSONDecoder().decode(ReadsbList<ReadsbAircraft>.self, from: body)
            #expect(list.reports(at: .zero, around: nil).count == 1000)
        }
    }

    @Test("The surroundings of the user")
    func scene() async throws {
        let area = CoverageArea(center: center, radius: 100)
        try await measure("Create a scene", limit: .milliseconds(100)) {
            #expect(SkyScene(of: snapshot, in: area, at: .zero).flights.count > 100)
        }
    }

    @Test("The map")
    func map() async throws {
        let request = MapRequest(viewport: viewport)
        var picture = MapPicture(for: request, of: snapshot, at: .zero)
        try await measure("Create a picture of \(picture.aircraft.count) aircraft", limit: .milliseconds(200)) {
            picture = MapPicture(for: request, of: snapshot, at: .zero, previous: picture)
        }
        try await measure("Create the background", limit: .milliseconds(100)) { _ = MapBackground(for: viewport) }

        // These are needed for every frame, which leaves 8 milliseconds at 120 frames per second.
        var frame = MapFrame(of: picture, in: viewport, at: .zero)
        try await measure("Compute a frame with \(frame.symbols.count) symbols", limit: .milliseconds(2)) {
            frame = MapFrame(of: picture, in: viewport, at: Timestamp(seconds: 10))
        }
        var layout = LabelLayout(characterSize: CGSize(width: 7, height: 13), symbolSize: 16)
        let items = frame.symbols.map { LabelLayout.Item($0, priority: 0) }
        let positions = frame.symbols.map(\.position)
        try await measure("Find room for the names", limit: .milliseconds(3)) {
            #expect(!layout.place(items, around: positions, in: viewport.size, limit: 60).isEmpty)
        }
    }

    @Test("As many aircraft as are in the air in the whole world, on a map of a continent")
    func world() async throws {
        var sky = SimulatedSky(count: 20_000, around: center, radius: 1400, seed: 1)
        // Ground stations rebroadcast some aircraft under addresses that they have made up.
        for index in stride(from: 0, to: sky.aircraft.count, by: 20) {
            sky.aircraft[index].address = AircraftAddress(rawValue: UInt32(1 << 24 | index))
        }
        func scan(at elapsed: Seconds) -> TrafficScan {
            let positions = sky.positions(at: Date(timeIntervalSince1970: elapsed))
            let time = Timestamp(seconds: elapsed)
            let reports = positions.map { $0.report(timestamp: time) }
            return TrafficScan(provider: .adsbLol, coverage: nil, timestamp: time, reports: reports)
        }
        let store = TrackStore()
        await store.ingest(scan(at: 0))
        var scans = (1...20).map { index in
            var scan = scan(at: Double(index) * 5)
            // A single query never returns more than about this many.
            scan.reports.removeLast(scan.reports.count - 1500)
            return scan
        }
        try await measure("Merge a scan of 1,500 of 20,000 aircraft", limit: .milliseconds(100)) {
            await store.ingest(scans.removeFirst())
        }
        let viewport = MapViewport(around: center, radius: 1000, size: CGSize(width: 440, height: 956))
        let snapshot = store.snapshot
        let request = MapRequest(viewport: viewport)
        var picture = MapPicture(for: request, of: snapshot, at: .zero)
        try await measure("Create a picture of \(picture.totalCount) aircraft", limit: .milliseconds(200)) {
            picture = MapPicture(for: request, of: snapshot, at: .zero, previous: picture)
        }
    }

    @Test("The longest part of a recording that fits into the memory")
    func recording() async throws {
        let folder = try TemporaryFolder()
        let database = Database(path: folder.path("recording.sqlite"), schema: [TrafficRecorder.schema])
        let tracks = snapshot.tracks.values.map { $0 }
        let start = Date(timeIntervalSince1970: 1_798_315_200)
        try await database.write { connection in
            for index in 0..<TrafficRecorder.maximumPositionCount {
                let date = start + Double(index) / 10
                try RecordedPosition(tracks[index % tracks.count], date: date).insert(into: connection)
            }
        }
        let recorder = TrafficRecorder(database: database, tracks: TrackStore(), environment: CoreEnvironment()) { 24 }
        let map = MapViewport(around: center, radius: 700, size: CGSize(width: 440, height: 956))
        try await measure("Load \(TrafficRecorder.maximumPositionCount) positions", limit: .seconds(3), runCount: 5) {
            let recording = try await recorder.recording(of: start...start + 86_400, on: map)
            #expect(recording.period.upperBound < start + 86_400)
        }
    }

    @Test("The search")
    func search() async throws {
        try await measure("Search for a name", limit: .milliseconds(100)) {
            #expect(!TrafficSearch(for: "san fr", in: snapshot, at: .zero, near: center).results.isEmpty)
        }
    }

    /// As many aircraft as around New York on a busy day.
    private var busyScene: SkyScene {
        let sky = SimulatedSky(count: 250, around: center, radius: 50, seed: 2)
        let reports = sky.positions(at: Date(timeIntervalSince1970: 0)).map { $0.report(timestamp: Timestamp.zero) }
        let area = CoverageArea(center: center, radius: 50)
        return SkyScene(of: TrackSnapshot(of: reports), in: area, at: .zero)
    }

    @Test("What the pages about the surroundings compute every second")
    func pages() async throws {
        let scene = busyScene
        let clock = Simulation().environment.clock
        try await measure("List \(scene.flights.count) aircraft", limit: .milliseconds(10)) {
            #expect(!scene.nearbyFlights(at: .zero).isEmpty)
        }
        try await measure("Look for crossings of the sun and the moon", limit: .milliseconds(20)) {
            _ = scene.celestialCrossings(after: .zero, clock)
        }
        try await measure("Forecast the noise", limit: .milliseconds(20)) {
            #expect(!scene.noiseForecast(above: 40).noises.isEmpty)
        }
    }

    @Test("What happens in the sky")
    func events() async throws {
        let sky = SimulatedSky(count: 1000, around: center, radius: 150, seed: 3)
        let store = TrackStore()
        // Every aircraft has a history of half an hour.
        for time in stride(from: 0, through: 1800, by: 10) as StrideThrough<Seconds> {
            let reports = sky.positions(at: Date(timeIntervalSince1970: time)).map {
                $0.report(timestamp: Timestamp(seconds: time))
            }
            await store.ingest(
                TrafficScan(provider: .adsbLol, coverage: nil, timestamp: Timestamp(seconds: time), reports: reports)
            )
        }
        let aircraft = await store.airborneAircraft(at: Timestamp(seconds: 1800))
        try await measure("Look for events among \(aircraft.count) aircraft", limit: .milliseconds(200)) {
            _ = EventDetector(aircraft).observations
        }
    }

    @Test("The upper air")
    func upperAir() async throws {
        let reports = [0.0, 240, 480].flatMap { time in
            sky.positions(around: center, radius: 250, at: Date(timeIntervalSince1970: time)).map { position in
                var report = position.report(timestamp: Timestamp(seconds: time))
                (report.source, report.geometricAltitude) = (.adsb, report.altitude.feet)
                return report
            }
        }
        try await measure("Measure the upper air with \(reports.count) reports", limit: .milliseconds(100)) {
            #expect(UpperAir(from: reports, around: center) != nil)
        }
    }

    @Test("The picture of the day")
    func dayPicture() async throws {
        var builder = RecordedPath.Builder(center: center)
        let sky = SimulatedSky(count: 2000, around: center, radius: 40, seed: 4)
        for (index, time) in stride(from: 0, to: 43_200, by: 20).enumerated() {
            // About 170 at the same time, each for an hour.
            for aircraft in sky.aircraft.indices where aircraft % 12 == index / 180 {
                let position = sky.aircraft[aircraft].position(after: Double(time % 600))
                let report = position.report(timestamp: Timestamp(seconds: Double(time)))
                let date = Date(timeIntervalSince1970: 1_798_315_200 + Double(time))
                builder.add(RecordedPosition(Track(report), date: date))
            }
        }
        let traffic = DailyTraffic(builder.paths(), in: CoverageArea(center: center, radius: 25))
        let texts = DayPicture.Texts(date: "December 28", counts: [("1", "aircraft")], facts: [("Highest", "UAL1")])
        let types = ["B738", "A320", "B77W"].compactMap { Atlas.bundled.aircraftType($0) }
        try await measure("Draw the paths of \(traffic.paths.count) aircraft", limit: .seconds(1), runCount: 5) {
            _ = await DayPicture(of: traffic, types, on: nil, texts)
        }
    }

    @Test("The sight")
    func sight() async throws {
        let scene = busyScene
        let renderer = SightRenderer()
        let captions = SightCaptions(sun: "Sun", sunWarning: "Do not look at it", moon: "Moon")
        var azimuth = 0.0
        try await measure("Draw a frame of the sight", limit: .milliseconds(8), runCount: 300) {
            azimuth += 1.2
            let snapshot = SightSnapshot(
                attitude: DeviceAttitude(azimuth: azimuth, elevation: 25),
                fieldOfView: SightProjection.standardFieldOfView,
                isOnPicture: true,
                scene: scene,
                time: Timestamp(seconds: azimuth / 60),
                date: Date(timeIntervalSince1970: 1_798_315_200),
                landmarks: [],
                units: .aviation,
                highlighted: scene.flights.first?.id,
                aimedAt: nil,
                guide: scene.flights.last?.id
            )
            _ = renderer.frame(of: snapshot, size: CGSize(width: 440, height: 956), captions)
        }
    }

    @Test("The scope")
    func scope() async throws {
        let scene = busyScene
        let layout = ScopeLayout(
            ScopeLayout.Screen(size: CGSize(width: 440, height: 956), topInset: 62, bottomInset: 96),
            range: 50
        )
        var map = BaseMap(center: center, radius: 50)
        map.land = [
            [(39.7, -75.4), (39.7, -72.6), (41.7, -72.6), (41.7, -75.4), (39.7, -75.4)]
                .map { Coordinate(clampingLatitude: $0.0, longitude: $0.1) }
        ]
        let contents = ScopeBackground.Contents(location: center, layout: layout, map: map, units: .aviation)
        try await measure("Create the background of the scope", limit: .milliseconds(300)) {
            _ = ScopeBackground(contents)
        }

        let background = ScopeBackground(contents)
        let renderer = ScopeRenderer()
        let captions = ScopeCaptions(place: "New York", time: "12:00:00 PM", comingUp: "Coming up") { visible, _ in
            ["\(visible) aircraft"]
        }
        var seconds = 0.0
        func snapshot() -> ScopeSnapshot {
            seconds += 1.0 / 60
            return ScopeSnapshot(
                background: background,
                scene: scene,
                time: Timestamp(seconds: seconds),
                date: Date(timeIntervalSinceReferenceDate: seconds),
                highlighted: scene.flights.first?.id,
                awaited: Set(scene.flights.prefix(3).map(\.id))
            )
        }
        // After ten turns, the screen is full.
        for _ in 0..<3000 { _ = renderer.frame(of: snapshot()) }
        let count = renderer.frame(of: snapshot()).targets.count
        try await measure("Draw a frame of the scope with \(count) aircraft", limit: .milliseconds(8), runCount: 300) {
            _ = renderer.frame(of: snapshot())
        }
        try await measure("Draw what is around the map", limit: .milliseconds(8), runCount: 100) {
            _ = renderer.surround(of: snapshot(), captions)
        }
    }
}
