import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Life cycle of the engine")
struct AircraftCoreTests {
    private let device: TestDevice

    init() throws { device = try TestDevice() }

    @Test("updates everything in the foreground")
    func updatesInForeground() throws {
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 120)
            #expect(try #require(core.scene.value).flights.count > 5)
            #expect(core.surroundingsCoverage.value == .complete)
            #expect((20...45).contains(core.scene.revision.number))
            #expect(core.baseMap.value?.missingParts == [])
            #expect(core.spotterLog.today.value.aircraftCount > 5)
            #expect(core.mapPicture.value == nil, "No map is visible.")
        }
        #expect(device.network.violations.isEmpty)
        #expect(device.errors.value.isEmpty)
    }

    @Test("sends nothing in the background, and has closed all databases")
    func stopsInBackground() throws {
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 30)
            #expect(try !device.areDatabasesClosed)
        }
        #expect(try device.areDatabasesClosed)
        let requestCount = device.positionRequestCount
        try device.advance(by: 3600)
        #expect(device.positionRequestCount == requestCount)

        try device.run(core) { try device.advance(by: 10) }
        #expect(device.positionRequestCount > requestCount)
        #expect(try device.areDatabasesClosed)
    }

    @Test("backs up the data of the user once a day")
    func createsBackups() throws {
        let core = device.makeCore()
        let backup = URL(filePath: device.folder.path("user.sqlite-backup"))
        func hasBackup() -> Bool { FileManager.default.fileExists(atPath: backup.path(percentEncoded: false)) }

        try device.run(core) { try device.advance(by: 10) }
        #expect(hasBackup())
        try FileManager.default.removeItem(at: backup)
        try device.advance(by: 23 * 3600)
        try device.run(core) { try device.advance(by: 10) }
        #expect(!hasBackup())
        try device.advance(by: 3600)
        try device.run(core) { try device.advance(by: 10) }
        #expect(hasBackup())
    }

    @Test("can be stopped and started again at any moment", arguments: 1...10 as ClosedRange<UInt64>)
    func restartsAtAnyMoment(seed: UInt64) throws {
        let device = try TestDevice(seed: seed)
        let core = device.makeCore()
        for step in 0..<5 {
            try device.run(core) { try device.advance(by: Double((seed * 7 + UInt64(step) * 3) % 11) * 0.3) }
            #expect(try device.areDatabasesClosed)
        }
        try device.run(core) { try device.advance(by: 20) }
        #expect(core.scene.value != nil)
        #expect(device.network.violations.isEmpty)
        #expect(device.errors.value.isEmpty)
    }

    @Test("shows the traffic on the map as soon as it is visible")
    func showsMap() throws {
        let core = device.makeCore()
        let size = CGSize(width: 400, height: 800)
        let request = MapRequest(viewport: MapViewport(around: .sanFrancisco, radius: 40, size: size))
        try device.run(core) {
            try device.advance(by: 10)
            core.setMapRequest(request)
            try device.advance(by: 0.1)
            #expect(try #require(core.mapPicture.value).totalCount > 5, "The traffic is already known.")
            try device.advance(by: 20)
            #expect(core.mapCoverage.value == .complete)

            var filteredRequest = request
            filteredRequest.traffic.filter.groups = [.military]
            core.setMapRequest(filteredRequest)
            try device.advance(by: 0.1)
            let picture = try #require(core.mapPicture.value)
            #expect(picture.aircraft.allSatisfy { $0.track.isMilitary })

            core.setMapRequest(nil)
            try device.advance(by: 0.1)
            #expect(core.mapPicture.value == nil)
        }
    }

    @Test("applies new settings at once")
    func appliesSettings() throws {
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 70)
            #expect(core.scene.value?.area.radius == 25)
            #expect(core.scene.value?.flights.contains { $0.track.altitude.isGround } == false)
            var settings = CoreSettings()
            settings.radius = 50
            settings.includesGroundTraffic = true
            core.setSettings(settings)
            try device.advance(by: 0.5)
            #expect(core.scene.value?.area.radius == 50)
            #expect(core.scene.value?.flights.contains { $0.track.altitude.isGround } == true)
        }
    }

    @Test("loads the base map of a larger area when the user changes the radius")
    func followsRadius() throws {
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 10)
            #expect(core.baseMap.value?.radius == 25)
            var settings = CoreSettings()
            settings.radius = 50
            core.setSettings(settings)
            try device.advance(by: 10)
            #expect(core.baseMap.value?.radius == 50)
            #expect(core.baseMap.value?.missingParts == [])
        }
    }

    @Test("always shows roads while the user travels")
    func keepsBaseMapWhileTravelling() throws {
        device.network[.baseMaps] = .slow
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 20)
            #expect(core.baseMap.value?.missingParts == [])
            // 60 miles in 48 minutes, along the coast to the north.
            for step in 0..<480 {
                let latitude = Coordinate.sanFrancisco.latitude + Double(step) / 480
                core.setLocation(.known(Coordinate(clampingLatitude: latitude, longitude: -122.4)))
                try device.advance(by: 6)
                let map = try #require(core.baseMap.value)
                #expect(map.missingParts == [])
                #expect(abs(map.center.latitude - latitude) < 0.15)
            }
            // At the other end of the world, the old map is of no use.
            core.setLocation(.known(Coordinate(clampingLatitude: 0, longitude: 0)))
            try device.advance(by: 0.5)
            #expect(core.baseMap.value?.center.latitude == 0)
        }
    }

    @Test("follows the user, but not every step")
    func followsUser() throws {
        let core = device.makeCore()
        let nextDoor = Coordinate(clampingLatitude: 37.7705, longitude: -122.42)
        core.setLocation(.known(nextDoor))
        #expect(core.location == .known(.sanFrancisco))
        try device.run(core) {
            try device.advance(by: 10)
            let oakland = Coordinate(clampingLatitude: 37.8, longitude: -122.27)
            core.setLocation(.known(oakland))
            try device.advance(by: 1)
            #expect(core.scene.value?.area.center == oakland)
        }
    }

    @Test("keeps the databases closed in the background, even if a page is still open")
    func protectsDatabases() throws {
        let core = device.makeCore()
        let address = try #require(device.network.sky.aircraft.first).address
        let page = core.environment.startTask { for await _ in core.flightDetails(of: address) {} }
        try device.run(core) { try device.advance(by: 20) }
        #expect(try device.areDatabasesClosed)
        try device.advance(by: 30)
        #expect(try device.areDatabasesClosed)
        page.cancel()
        try device.simulation.run { await page.value }
        #expect(device.network.violations.isEmpty)
    }

    @Test("works without its databases, for example before the device has been unlocked, and stores everything later")
    func survivesMissingDatabases() throws {
        let core = device.makeCore()
        try FileManager.default.removeItem(at: device.folder.url)
        let start = core.environment.clock.date
        try device.run(core) {
            try device.advance(by: 90)
            #expect(try #require(core.scene.value).flights.count > 5)
            #expect(!device.errors.value.isEmpty)
            try FileManager.default.createDirectory(at: device.folder.url, withIntermediateDirectories: true)
            try device.advance(by: 60)
        }
        #expect(device.network.violations.isEmpty)
        #expect(core.spotterLog.today.value.aircraftCount > 5)
        let periods = try device.simulation.run { try await core.recorder.periods() }
        #expect(periods.count == 1)
        #expect(try #require(periods.first).start.timeIntervalSince(start) < 15)
    }
}
