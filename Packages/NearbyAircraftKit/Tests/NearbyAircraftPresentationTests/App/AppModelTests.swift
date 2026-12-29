import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("App", .onSimulatedPhone)
struct AppModelTests {
    // MARK: Life cycle

    @Test("does nothing until the user has read why it needs the location")
    func beginsWithWelcome() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.storage = [:]
            phone.openApp()
            #expect(!phone.app.hasFinishedWelcome)
            try await phone.wait(60)
            #expect(phone.requestCount == 0)
            #expect(!phone.hasAskedForLocation)
            phone.app.finishWelcome()
            try await phone.wait(10)
            #expect(phone.hasAskedForLocation)
            #expect(phone.app.scene.value != nil)
            try await phone.expectOrderlyExit()
        }
        try phone.killApp()
        try phone.run { #expect(phone.app.hasFinishedWelcome) }
    }

    @Test("leaves nothing behind when the user leaves it, at any moment", arguments: 1...10 as ClosedRange<UInt64>)
    func stopsInBackground(seed: UInt64) throws {
        let phone = try SimulatedPhone(seed: seed)
        try phone.run {
            for step in 0..<3 as Range<UInt64> {
                phone.openApp()
                try await phone.wait(Double((seed * 7 + step * 3) % 11) * 0.3)
                try await phone.expectOrderlyExit()
            }
            #expect(phone.widgetReloadCount == 3)
            #expect(phone.device.errors.value == [])
        }
    }

    @Test("continues when the user returns while it is still closing the databases")
    func returnsAtOnce() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(10)
            for _ in 0..<5 {
                phone.leaveApp()
                phone.openApp()
            }
            try await phone.wait(10)
            let scene = try #require(phone.app.scene.value)
            #expect(phone.app.clock.now - scene.timestamp < 10)
            #expect(phone.backgroundTaskCount == 0)
            try await phone.expectOrderlyExit()
            #expect(phone.device.errors.value == [])
        }
    }

    @Test("shows current traffic again after a night in the background")
    func returnsAfterHours() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(20)
            phone.leaveApp()
            try await phone.wait(8 * 3600)
            phone.openApp()
            try await phone.wait(0.1)
            guard case .loading = phone.app.surroundings else { throw Unexpected() }
            #expect(phone.app.mapCoverage.value == .loading)
            try await phone.wait(10)
            let scene = try #require(phone.app.scene.value)
            #expect(phone.app.clock.now - scene.timestamp < 10)
            #expect(scene.flights.count > 3)
            #expect(try #require(phone.app.map.picture.value).totalCount > 3)
        }
    }

    // MARK: Network

    @Test("reports an outage, and loads new traffic as soon as the device is online again")
    func recoversFromOutage() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(20)
            phone.network.send(NetworkState(isOnline: false, dataUsage: .unrestricted))
            for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = .unreachable }
            try await phone.wait(100)
            guard case .scene(let old, isUpToDate: false) = phone.app.surroundings else { throw Unexpected() }

            for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = .normal }
            phone.network.send(NetworkState(isOnline: true, dataUsage: .reduced))
            try await phone.wait(5)
            guard case .scene(let new, isUpToDate: true) = phone.app.surroundings else { throw Unexpected() }
            #expect(new.timestamp > old.timestamp)
        }
    }

    @Test("says that there is no connection if there never was one")
    func beginsWithoutConnection() throws {
        let phone = try SimulatedPhone()
        phone.device.setPositionServers(.unreachable)
        try phone.run {
            phone.openApp()
            try await phone.wait(60)
            guard case .noConnection = phone.app.surroundings else { throw Unexpected() }
        }
    }

    // MARK: Settings

    @Test("applies settings at once and keeps them")
    func keepsSettings() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(10)
            phone.app.settings.core.radius = 50
            phone.app.settings.mapFilter.groups = [.military]
            phone.app.settings.units = .metric
            try await phone.wait(1)
            #expect(phone.app.scene.value?.area.radius == 50)
            let picture = try #require(phone.app.map.picture.value)
            #expect(picture.aircraft.allSatisfy { $0.track.isMilitary })
        }
        try phone.killApp()
        try phone.run {
            #expect(phone.app.settings.units == .metric)
            #expect(phone.app.settings.core.radius == 50)
        }
    }

    @Test("begins with the defaults if the stored settings cannot be read, and says so in the log")
    func survivesDamagedSettings() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.storage[.settings] = Data("{".utf8)
            #expect(phone.app.settings == AppSettings())
        }
        #expect(phone.device.errors.value.count == 1)
    }

    // MARK: Navigation

    @Test("opens links from widgets and notifications")
    func opensLinks() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            let app = phone.app
            for (link, tab) in [(DeepLink.nearby, AppModel.Tab.nearby), (.alerts, .alerts)] {
                app.page = .settings
                phone.onOpen(link.url)
                #expect(app.tab == tab)
                #expect(app.page == nil)
            }
            app.open(DeepLink.aircraft(.test).url)
            #expect(app.page == .aircraft(.test))
            app.open(try #require(URL(string: "https://example.com")))
            #expect(app.page == .aircraft(.test))
        }
    }

    @Test("opens what the search has found")
    func opensSearchResults() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            let app = phone.app
            let airport = try #require(Atlas.bundled.airport("SFO"))
            app.open(.aircraft(Track(.test())))
            #expect(app.page == .aircraft(.test))
            app.open(.airport(airport))
            #expect(app.page == .airport(airport))
            app.showOnMap(airport)
            #expect(app.page == nil)
            #expect(app.tab == .map)

            app.tab = .search
            let airline = try #require(Atlas.bundled.airline(icao: "UAL"))
            app.open(.airline(airline, aircraftCount: 3))
            #expect(app.map.searchFilter?.name == airline.name)
            #expect(app.tab == .map)
            app.open(.type("B738", model: "Boeing 737-800", aircraftCount: 3))
            #expect(app.map.searchFilter?.name == "B738")
        }
    }
}

/// The app is in a state that the test does not expect.
struct Unexpected: Error {}
