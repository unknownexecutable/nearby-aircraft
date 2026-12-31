import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Location and privacy")
struct LocationPrivacyTests {
    private static let denver = Coordinate(clampingLatitude: 39.8, longitude: -104.7)

    private static func settings(fixedLocation: Coordinate?) -> CoreSettings {
        var settings = CoreSettings()
        settings.fixedLocation = fixedLocation
        return settings
    }

    /// Texts that are only part of a request or a file if it contains the location of the user.
    private static let traces: [String] = {
        let area = CoverageArea(center: .sanFrancisco, radius: Double(CoreSettings().radius))
        let map = BaseMapSource.emptyMap(for: area)
        // Longer texts are not in one piece in a database. The box is at the beginning of the query.
        return ["37.77", "-122.42", String(BaseMapQuery(map).url(for: .shoresAndTowns).absoluteString.prefix(200))]
    }()

    private static func revealsLocation(_ url: URL) -> Bool { traces.contains { url.absoluteString.contains($0) } }

    /// Returns the files that contain the location of the user in any form, even in unused parts.
    private func filesWithLocation(on device: TestDevice) throws -> [String] {
        let traces = Self.traces.map { Data($0.utf8) }
        let files = try FileManager.default.contentsOfDirectory(at: device.folder.url, includingPropertiesForKeys: nil)
        return try files.filter { file in
            let contents = try Data(contentsOf: file)
            return traces.contains { contents.contains($0) }
        }.map(\.lastPathComponent)
    }

    private func recordedPeriods(on device: TestDevice) throws -> [RecordedPeriod] {
        let core = device.makeCore()
        return try device.simulation.run { try await core.recorder.periods() }
    }

    /// Returns on how many days the app has counted what was in view at some place.
    private func countedDays(on device: TestDevice) throws -> Int? {
        let database = try SQLiteConnection(device.folder.path("user.sqlite"), .readOnly)
        return try database.query("SELECT count(*) FROM view_day") { $0.integer(0) }.first
    }

    // MARK: Withdrawing the permission

    @Test("everything about the location is deleted as soon as the user withdraws the permission")
    func deletesLocation() throws {
        let device = try TestDevice()
        let core = device.makeCore()
        try device.run(core) { try device.advance(by: 70) }
        #expect(try filesWithLocation(on: device) == ["cache.sqlite"])
        #expect(try !recordedPeriods(on: device).isEmpty)
        #expect(try countedDays(on: device) == 1)

        try device.run(core) {
            core.setLocation(.denied)
            try device.advance(by: 2)
            #expect(core.scene.value == nil)
            #expect(core.baseMap.value == nil)

            // Changing a setting must not bring the old location back.
            let requestCount = device.positionRequestCount
            var settings = CoreSettings()
            settings.radius = 50
            core.setSettings(settings)
            try device.advance(by: 300)
            #expect(device.positionRequestCount == requestCount)
        }
        #expect(try filesWithLocation(on: device) == [])
        #expect(try recordedPeriods(on: device).isEmpty)
        #expect(try countedDays(on: device) == 0)
        #expect(core.location == .denied)
    }

    @Test("everything is deleted at any moment of an update", arguments: 1...20 as ClosedRange<UInt64>, [nil, denver])
    func deletesLocationDuringUpdate(seed: UInt64, fixedLocation: Coordinate?) throws {
        let device = try TestDevice(seed: seed)
        if seed.isMultiple(of: 3) { device.network[.baseMaps] = .slow }
        let core = device.makeCore()
        let size = CGSize(width: 400, height: 800)
        core.setMapRequest(MapRequest(viewport: MapViewport(around: .sanFrancisco, radius: 40, size: size)))
        try device.run(core) {
            try device.advance(by: Double(seed) * 0.37)
            core.setMapRequest(nil)
            core.setSettings(Self.settings(fixedLocation: fixedLocation))
            core.setLocation(.denied)
            // A request can be waiting for the minimum interval of its server.
            let end = device.simulation.clock.trueDate + 1.5
            // Without this, the requests that are under way are canceled.
            if seed.isMultiple(of: 2) {
                try device.advance(by: 0.1 + Double(seed % 5) * 1.3)
                if fixedLocation == nil { #expect(core.baseMap.value == nil) }
            }
            #expect(device.network.requestedURLs(since: end).allSatisfy { !Self.revealsLocation($0) })
        }
        if fixedLocation == nil {
            #expect(core.scene.value == nil)
            #expect(core.baseMap.value == nil)
        }
        #expect(try filesWithLocation(on: device) == [])
        #expect(try recordedPeriods(on: device).isEmpty)
        #expect(try device.areDatabasesClosed)
    }

    @Test("everything is deleted even if the device has terminated the last widget during its refresh")
    func deletesLocationOfTerminatedWidget() throws {
        let device = try TestDevice()
        device.setPositionServers(.unresponsive)
        let widget = device.makeCore()
        let refresh = widget.environment.startTask { _ = try? await widget.refresh(for: .widget, timeout: 20) }
        try device.advance(by: 5)
        // The files are what remains if the process ends at this moment.
        let next = try TestDevice()
        for file in try FileManager.default.contentsOfDirectory(at: device.folder.url, includingPropertiesForKeys: nil)
        {
            try FileManager.default.copyItem(at: file, to: next.folder.url.appending(path: file.lastPathComponent))
        }
        refresh.cancel()
        try device.simulation.run { await refresh.value }

        #expect(try filesWithLocation(on: next) != [])
        try next.run(next.makeCore(location: .denied)) { try next.advance(by: 1) }
        #expect(try filesWithLocation(on: next) == [])
    }

    @Test("what has been stored since then remains")
    func deletesOnlyOnce() throws {
        let device = try TestDevice()
        device.network.routes = ["UAL1": ["LAX", "SFO"]]
        let core = device.makeCore()
        try device.run(core) { try device.advance(by: 10) }
        core.setLocation(.denied)
        for _ in 1...3 {
            try device.run(core) { try device.advance(by: 2) }
            _ = try device.simulation.run { try await core.routes.route(of: "UAL1") }
        }
        let requests = device.network.requestedURLs(since: .distantPast).filter { $0.lastPathComponent == "UAL1.json" }
        #expect(requests.count == 1)
    }

    @Test("the recording of other places is kept without the permission")
    func keepsOtherRecording() throws {
        let device = try TestDevice()
        let core = device.makeCore(location: .denied)
        let size = CGSize(width: 400, height: 800)
        core.setMapRequest(MapRequest(viewport: MapViewport(around: .sanFrancisco, radius: 30, size: size)))
        try device.run(core) {
            try device.advance(by: 60)
            var settings = CoreSettings()
            settings.radius = 50
            core.setSettings(settings)
            try device.advance(by: 60)
        }
        let period = try #require(recordedPeriods(on: device).first)
        #expect(period.end.timeIntervalSince(period.start) > 100)
    }

    @Test("the app works again when the user grants the permission later")
    func acceptsLaterPermission() throws {
        let device = try TestDevice()
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try device.advance(by: 30)
            #expect(device.positionRequestCount == 0)
            core.setLocation(.known(.sanFrancisco))
            try device.advance(by: 10)
            #expect(core.scene.value != nil)
            #expect(core.baseMap.value?.missingParts == [])
        }
    }

    // MARK: Fixed place

    @Test(
        "everything about the location is also deleted while the app observes a fixed place, but nothing about that place"
    )
    func deletesLocationAtFixedPlace() throws {
        let device = try TestDevice()
        let settings = Self.settings(fixedLocation: Self.denver)
        try device.run(device.makeCore()) { try device.advance(by: 70) }
        for _ in 1...2 {
            let core = device.makeCore(settings: settings, location: .denied)
            try device.run(core) {
                try device.advance(by: 10)
                #expect(core.scene.value?.area.center == Self.denver)
                #expect(core.baseMap.value?.missingParts == [])
            }
            #expect(try filesWithLocation(on: device) == [])
            #expect(try recordedPeriods(on: device).isEmpty)
        }
        #expect(device.network.requests(to: .baseMaps).count == 2 * BaseMap.Part.allCases.count)
    }

    @Test("a fixed place does not replace the last known location")
    func keepsLastLocation() throws {
        let device = try TestDevice()
        let core = device.makeCore(settings: Self.settings(fixedLocation: Self.denver))
        try device.run(core) { try device.advance(by: 10) }
        let last = try #require(try device.simulation.run { await core.lastKnownLocation() })
        #expect(last.distance(to: .sanFrancisco) < 1)
    }

    @Test("the traffic at a fixed place disappears as soon as the user wants to see their surroundings again")
    func leavesFixedPlace() throws {
        let device = try TestDevice()
        let core = device.makeCore(settings: Self.settings(fixedLocation: Self.denver), location: .unknown)
        try device.run(core) {
            try device.advance(by: 5)
            #expect(core.scene.value != nil)
            core.setSettings(CoreSettings())
            try device.advance(by: 1)
            #expect(core.scene.value == nil)
        }
    }

    // MARK: Unknown location

    @Test("nothing is sent before the location is known for the first time")
    func waitsForLocation() throws {
        let device = try TestDevice()
        let core = device.makeCore(location: .unknown)
        try device.run(core) { try device.advance(by: 60) }
        #expect(core.location == .unknown)
        #expect(core.scene.value == nil)
        #expect(device.positionRequestCount == 0)
    }

    @Test("the last location, rounded, is used if the device needs more than 8 seconds to determine it")
    func usesLastLocation() throws {
        let device = try TestDevice()
        let exactLocation = Coordinate(clampingLatitude: 37.774929, longitude: -122.419416)
        let first = device.makeCore(location: .known(exactLocation))
        try device.run(first) { try device.advance(by: 10) }

        let second = device.makeCore(location: .unknown)
        try device.run(second) {
            try device.advance(by: 7)
            #expect(second.location == .unknown)
            try device.advance(by: 10)
            let location = try #require(second.location.coordinate)
            #expect(location != exactLocation)
            #expect(location.distance(to: exactLocation) < 0.8)
            #expect(second.scene.value != nil)
        }
        let widget = device.makeCore(location: .unknown)
        let scene = try device.simulation.run { try await widget.refresh(for: .widget, timeout: 20) }
        #expect(!scene.flights.isEmpty)
    }
}
