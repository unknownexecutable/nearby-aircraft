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
            try phone.storage.setData(Data("false".utf8), for: .hasFinishedWelcome)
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
            phone.app.showMap()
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

    @Test("does not believe that the user is still where they were an hour ago")
    func forgetsLocation() throws {
        let phone = try SimulatedPhone()
        let destination = Coordinate(clampingLatitude: 38.6, longitude: -121.5)
        try phone.run {
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.app.core.ownLocation == .sanFrancisco)
            phone.leaveApp()
            try await phone.wait(3600)
            phone.location = .known(destination)
            phone.openApp()
            #expect(phone.app.core.ownLocation == nil)
            try await phone.wait(10)
            #expect(phone.app.core.ownLocation == destination)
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

    /// The number of requests in five minutes.
    @MainActor
    private func requestCount(of phone: SimulatedPhone) async throws -> Int {
        // What has begun before does not count.
        try await phone.wait(60)
        let start = phone.requestCount
        try await phone.wait(300)
        return phone.requestCount - start
    }

    @Test("draws and asks less often to save energy")
    func savesEnergy() throws {
        let phone = try SimulatedPhone()
        try phone.withMap { map in
            let (interval, longerInterval): (Seconds, Seconds) = (1 / 60, 1 / 30)
            // So close that the aircraft move fast on the screen.
            map.zoom(by: 100, around: .zero)
            try await phone.wait(5)
            #expect(phone.app.minimumFrameInterval == nil)
            #expect(map.frameInterval == interval)
            phone.savesEnergy.send(true)
            try await phone.wait(1)
            #expect(phone.app.minimumFrameInterval == longerInterval)
            #expect(map.frameInterval == longerInterval)

            map.zoom(by: 1e-4, around: .zero)
            let count = try await requestCount(of: phone)
            phone.savesEnergy.send(false)
            let unlimitedCount = try await requestCount(of: phone)
            #expect(unlimitedCount > count + 10)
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

    @Test("needs no server if the user has a receiver")
    func usesReceiver() throws {
        let phone = try SimulatedPhone()
        phone.device.setPositionServers(.unreachable)
        try phone.run {
            phone.app.settings.core.receiverAddress = "raspberrypi.local"
            phone.openApp()
            try await phone.wait(60)
            guard case .scene(let scene, isUpToDate: true) = phone.app.surroundings else { throw Unexpected() }
            #expect(scene.flights.count > 3)
            guard case .receiving = phone.app.receiverStatus.value else { throw Unexpected() }

            // It does not know what flies above another place.
            phone.app.settings.core.fixedLocation = Coordinate(clampingLatitude: 48.1, longitude: 11.6)
            try await phone.wait(60)
            guard case .noConnection = phone.app.surroundings else { throw Unexpected() }
            phone.app.settings.core.fixedLocation = nil
            try await phone.wait(10)

            phone.device.network[.receiver] = .unreachable
            try await phone.wait(60)
            #expect(phone.app.receiverStatus.value == .unreachable)
            guard case .scene(_, isUpToDate: false) = phone.app.surroundings else { throw Unexpected() }
        }
    }

    // MARK: Settings

    @Test("applies settings at once and keeps them")
    func keepsSettings() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.app.showMap()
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

    @Test("says that a setting will be lost if there is no space left, and stores it as soon as there is some again")
    func reportsUnstoredSettings() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            phone.isStorageFull = true
            phone.app.settings.units = .metric
            #expect(phone.app.problem == .changeNotStored)
            // Not after every letter.
            phone.app.problem = nil
            for address in ["p", "pi", "pi."] { phone.app.settings.core.receiverAddress = address }
            #expect(phone.app.problem == nil)
            phone.isStorageFull = false
            phone.app.settings.core.receiverAddress = ""
            phone.isStorageFull = true
            phone.app.settings.core.radius = 50
            #expect(phone.app.problem == .changeNotStored)
            phone.isStorageFull = false
            phone.leaveApp()
        }
        try phone.killApp()
        try phone.run { #expect(phone.app.settings.units == .metric && phone.app.settings.core.radius == 50) }
    }

    @Test("begins with the defaults if the stored settings cannot be read, and says so in the log")
    func survivesDamagedSettings() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            try phone.storage.setData(Data("{".utf8), for: .settings)
            #expect(phone.app.settings == AppSettings())
        }
        #expect(phone.device.errors.value.count == 1)
    }

    @Test("knows who the user is, also if iOS has launched it before the first unlock of the phone")
    func survivesLaunchWhileLocked() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            phone.app.settings.units = .metric
            await phone.app.friends.join(as: "Robin")
            phone.leaveApp()
            try await phone.wait(5)
        }
        try phone.killApp()
        try phone.device.folder.setAvailable(false)
        try phone.run {
            await phone.onFriendsChange(.entries)
            _ = phone.app
            await phone.onFriendsChange(.entries)
            await phone.app.refreshInBackground()
            #expect(!phone.app.friends.hasJoined)
            #expect(phone.takeScheduledRefresh())
            try phone.device.folder.setAvailable(true)
            // The user unlocks the phone and opens the app, which is still running.
            phone.openApp()
            #expect(phone.app.hasFinishedWelcome)
            #expect(phone.app.settings.units == .metric)
            #expect(phone.app.friends.hasJoined)
            phone.app.settings.core.radius = 50
        }
        try phone.killApp()
        try phone.run { #expect(phone.app.settings.units == .metric) }
    }

    @Test("goes on when the user returns, even if iOS still waits for the answer to a question of the last time")
    func startsAgainWithOpenQuestion() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.allowsPhotoLibrary = false
            try phone.takeLockedPicture()
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.app.photos.unsavedCount == 1)
            try await phone.expectOrderlyExit()

            // The user has reset their answer in the settings of the phone.
            phone.allowsPhotoLibrary = nil
            phone.openApp()
            try await phone.wait(10)
            phone.leaveApp()
            try await phone.wait(1200)
            phone.openApp()
            try await phone.wait(10)
            guard case .scene(let scene, isUpToDate: true) = phone.app.surroundings else { throw Unexpected() }
            #expect(phone.app.clock.now - scene.timestamp < 15)
            phone.allowsPhotoLibrary = true
            try await phone.wait(5)
            #expect(phone.photoLibrary.count == 1)
            try await phone.expectOrderlyExit()
        }
    }

    // MARK: Navigation

    @Test("opens links from widgets and notifications")
    func opensLinks() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            let app = phone.app
            app.page = .settings
            phone.onOpen(.nearby, nil)
            #expect(app.tab == .today)
            #expect(app.page == nil)
            app.open(DeepLink.alerts.url)
            #expect(app.page == .alerts)
            app.open(DeepLink.aircraft(.test).url)
            #expect(app.page == .aircraft(.test))
            app.open(try #require(URL(string: "https://example.com")))
            #expect(app.page == .aircraft(.test))
            app.open(.sight(.test))
            #expect(app.isSightShown)
            #expect(app.page == nil)
            app.open(.card("B744"))
            #expect(!app.isSightShown)
            #expect(app.page == .card("B744"))
            app.open(.sounds)
            #expect(app.page == .sounds)
            app.isMapShown = true
            app.open(.radar)
            #expect(app.tab == .radar && !app.isMapShown)
            #expect(app.page == nil)
        }
    }

    @Test("opens nothing before the user has read why it needs the location")
    func ignoresLinksBeforeWelcome() throws {
        let phone = try SimulatedPhone()
        try phone.storage.setData(Data("false".utf8), for: .hasFinishedWelcome)
        try phone.run {
            phone.app.open(.sight(nil))
            #expect(!phone.app.isSightShown)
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
            #expect(app.tab == .radar && app.isMapShown)

            app.tab = .search
            let airline = try #require(Atlas.bundled.airline(icao: "UAL"))
            app.open(.airline(airline, aircraftCount: 3))
            #expect(app.map.searchFilter?.name == airline.name)
            #expect(app.tab == .radar && app.isMapShown)
            app.open(.type("B738", model: "Boeing 737-800", aircraftCount: 3))
            #expect(app.map.searchFilter?.name == "B738")

            phone.openApp()
            app.tab = .search
            let city = try #require(Atlas.bundled.cities(around: airport.coordinate, radius: 25).first)
            app.open(.city(city))
            #expect(app.tab == .radar && app.isMapShown)
            #expect(app.map.viewport.center.distance(to: city.coordinate) < 0.01)
        }
    }

    @Test(
        "shows on the map where something is going on, and which aircraft it is as long as it lasts",
        arguments: [false, true]
    )
    func showsEventOnMap(isOver: Bool) throws {
        let phone = try SimulatedPhone()
        try phone.run {
            let app = phone.app
            let place = Coordinate(clampingLatitude: 34.05, longitude: -118.24)
            var event = SkyEvent(
                id: UUID(),
                kind: .circling,
                aircraft: [SkyEvent.Aircraft(Track(.test()))],
                place: place,
                start: phone.date,
                end: phone.date,
                runway: nil,
                squawk: nil
            )
            event.isOver = isOver
            phone.openApp()
            app.tab = .today
            app.showOnMap(event)
            try await phone.wait(1)
            #expect(app.tab == .radar && app.isMapShown)
            #expect(app.map.viewport.center.distance(to: place) < 0.01)
            #expect(app.map.selection == (isOver ? nil : .test))
        }
    }

    @Test("tells whether the user can see an aircraft, and nothing as long as it is not known where they are")
    func findsVisualContact() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            let app = phone.app
            phone.openApp()
            try await phone.wait(10)
            let scene = try #require(app.scene.value)
            let address = try #require(scene.flights.first).id
            let flight = try #require(scene.nearbyFlight(address, at: app.clock.now))
            let contact = try #require(app.visualContact(with: flight, at: app.clock.now, in: nil))
            #expect(!contact.isWeatherKnown)
            #expect(!contact.isDark, "It is noon.")
            #expect(app.visualContact(with: flight, at: app.clock.now + 8 * 3600, in: nil)?.isDark == true)
        }
    }
}

/// The app is in a state that the test does not expect.
struct Unexpected: Error {}
