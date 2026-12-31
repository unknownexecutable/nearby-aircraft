import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Widget timeline")
struct WidgetTimelineTests {
    private let device: TestDevice

    init() throws { device = try TestDevice() }

    private func load(
        _ settings: CoreSettings = CoreSettings(),
        isLocationDenied: Bool = false,
        currentLocation: UserLocation = .known(.sanFrancisco)
    ) throws -> WidgetTimeline {
        let core = device.makeCore(settings: settings, location: .unknown)
        return try device.simulation.run {
            await WidgetTimeline.load(with: core, isLocationDenied: isLocationDenied) { currentLocation }
        }
    }

    private func scene(of timeline: WidgetTimeline) -> SkyScene? {
        if case .scene(let scene, _) = timeline.contents { scene } else { nil }
    }

    @Test("has the most pictures right after the refresh, and ends when the predictions are too old")
    func plansPictures() throws {
        let timeline = try load()
        let now = device.simulation.clock.date
        #expect(try #require(scene(of: timeline)).flights.count > 3)
        let times = timeline.dates.map { $0.timeIntervalSince(now).rounded() }
        #expect(times.prefix(3) == [0, 5, 10])
        #expect((340...360).contains(try #require(times.last)))
        #expect(times == times.sorted())
        #expect((20...30).contains(times.count))
        #expect(abs(timeline.refreshDate.timeIntervalSince(now) - 900) < 1)
        #expect(try device.areDatabasesClosed)
    }

    @Test("is worth more if there is something rare")
    func ratesScene() {
        func relevance(ofSceneWith types: [ShortCode]) -> Double {
            let reports = types.enumerated().map { index, type in
                PositionReport.test(AircraftAddress(rawValue: UInt32(index))) { $0.type = type }
            }
            let area = CoverageArea(center: .sanFrancisco, radius: 25)
            return SkyScene(of: TrackSnapshot(of: reports), in: area, at: .zero).widgetRelevance
        }
        #expect(relevance(ofSceneWith: ["B738", "B52"]) > relevance(ofSceneWith: ["B738"]))
    }

    @Test("shows the place that the user has chosen instead of the location")
    func showsFixedPlace() throws {
        var settings = CoreSettings()
        settings.fixedLocation = Coordinate(clampingLatitude: 37.5, longitude: -122)
        #expect(try scene(of: load(settings, isLocationDenied: true))?.area.center == settings.fixedLocation)
        #expect(try scene(of: load(settings))?.area.center == settings.fixedLocation)
    }

    @Test("shows the last location of the app if only the widget may not use the location")
    func usesLastLocation() throws {
        #expect(try scene(of: load(currentLocation: .denied)) == nil)
        try device.run(device.makeCore()) { try device.advance(by: 5) }
        let center = try #require(try scene(of: load(currentLocation: .denied))?.area.center)
        #expect(center.distance(to: .sanFrancisco) < 1)
    }

    @Test("shows nothing if the user does not allow the location")
    func respectsPermission() throws {
        try device.run(device.makeCore()) { try device.advance(by: 5) }
        let requestCount = device.positionRequestCount
        let timeline = try load(isLocationDenied: true)
        guard case .noLocation = timeline.contents else { throw UnexpectedContents(timeline.contents) }
        #expect(device.positionRequestCount == requestCount)
        #expect(timeline.dates.count == 1)
        #expect(timeline.refreshDate.timeIntervalSince(device.simulation.clock.date) > 3600)
    }

    @Test("tries again soon if no server responds in time", arguments: [.unreachable, .unresponsive] as [Behavior])
    func survivesOutage(behavior: Behavior) throws {
        device.setPositionServers(behavior)
        let start = device.simulation.clock.uptime
        let timeline = try load()
        guard case .noConnection = timeline.contents else { throw UnexpectedContents(timeline.contents) }
        #expect(device.simulation.clock.uptime - start < 20)
        #expect(abs(timeline.refreshDate.timeIntervalSince(device.simulation.clock.date) - 300) < 1)
    }

    @Test("has a sample for the widget gallery")
    func hasSample() {
        let scene = SkyScene.sample(at: .zero)
        #expect(scene.nearbyFlights(at: .zero).count == 6)
        #expect(scene.closestAircraft(at: .zero) != nil)
    }

    typealias Behavior = SimulatedNetwork.Behavior

    private struct UnexpectedContents: Error {
        let contents: WidgetTimeline.Contents

        init(_ contents: WidgetTimeline.Contents) { self.contents = contents }
    }
}
