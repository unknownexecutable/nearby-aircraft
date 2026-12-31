import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Location in the app", .onSimulatedPhone)
struct AppLocationTests {
    @Test("shows the last known location until the device has determined the current one")
    func beginsWithLastLocation() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(10)
            phone.leaveApp()
            try await phone.wait(10)
        }
        try phone.killApp()
        try phone.run {
            phone.location = .unknown
            phone.app.showMap()
            phone.openApp()
            try await phone.wait(1)
            #expect(phone.app.map.viewport.center.distance(to: .sanFrancisco) < 1)
            #expect(phone.app.scene.value == nil, "The device still has a few seconds.")
            try await phone.wait(15)
            #expect(phone.app.scene.value != nil)
            phone.app.settings.units = .metric
            try await phone.wait(1)
            #expect(phone.app.scene.value != nil, "Other settings have nothing to do with the location.")
            let oakland = Coordinate(clampingLatitude: 37.8, longitude: -122.27)
            phone.location = .known(oakland)
            try await phone.wait(1)
            #expect(phone.app.scene.value?.area.center == oakland)
            #expect(phone.app.map.viewport.center.distance(to: oakland) < 0.01)
        }
    }

    @Test("shows the whole world if the user does not allow the location, and their surroundings as soon as they do")
    func showsWorldWithoutPermission() throws {
        let phone = try SimulatedPhone(location: .unknown)
        try phone.run {
            phone.app.showMap()
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.requestCount == 0, "The user is still thinking about it.")
            guard case .loading = phone.app.surroundings else { throw Unexpected() }
            phone.location = .denied
            try await phone.wait(30)
            guard case .locationDenied = phone.app.surroundings else { throw Unexpected() }
            #expect(phone.app.map.viewport.milesPerPoint > 20)
            #expect(phone.app.map.picture.value != nil)
            #expect(!phone.app.showUserOnMap(isAnimated: false))

            phone.leaveApp()
            try await phone.wait(60)
            phone.location = .known(.sanFrancisco)
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.app.map.viewport.center.distance(to: .sanFrancisco) < 0.01)
            guard case .scene(_, isUpToDate: true) = phone.app.surroundings else { throw Unexpected() }
        }
    }

    @Test("forgets the surroundings when the user withdraws the permission", arguments: [true, false])
    func respectsWithdrawnPermission(isAppOpen: Bool) throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(20)
            #expect(phone.app.closestAircraft != nil)
            if isAppOpen {
                phone.location = .denied
                try await phone.wait(5)
                #expect(phone.app.closestAircraft == nil)
            } else {
                _ = try await phone.app.setAlertRule(AlertRule(name: "All", filter: TrackFilter()))
                phone.leaveApp()
                try await phone.wait(60)
                phone.location = .denied
                let count = phone.device.positionRequestCount
                await phone.app.refreshInBackground()
                #expect(phone.device.positionRequestCount == count)
            }
            #expect(phone.app.map.viewport.milesPerPoint > 20)
            #expect(phone.app.scene.value == nil)
            guard case .locationDenied = phone.app.surroundings else { throw Unexpected() }
            #expect(await phone.app.core.lastKnownLocation() == nil)
        }
    }

    @Test(
        "does not ask for the surroundings any more when the user comes back from the Settings app without the permission",
        arguments: [AppModel.Tab.radar, .collection]
    )
    func checksPermission(tab: AppModel.Tab) throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.app.showMap()
            phone.openApp()
            try await phone.wait(20)
            phone.app.tab = tab
            phone.leaveApp()
            try await phone.wait(60)
            phone.location = .denied
            let returnDate = phone.device.simulation.clock.trueDate
            phone.openApp()
            try await phone.wait(30)
            let urls = phone.device.network.requestedURLs(since: returnDate)
            #expect(urls.isEmpty == (tab == .collection), "The map shows the whole world.")
            #expect(urls.allSatisfy { !$0.absoluteString.contains("37.77") })
        }
    }

    @Test("no longer says that the location is turned off when the user has turned it on again")
    func noticesPermission() throws {
        let phone = try SimulatedPhone(location: .denied)
        try phone.run {
            phone.openApp()
            guard case .locationDenied = phone.app.surroundings else { throw Unexpected() }
            phone.leaveApp()
            phone.location = .unknown
            phone.openApp()
            guard case .loading = phone.app.surroundings else { throw Unexpected() }
        }
    }

    @Test("says that distances can be wrong if the user shares only an approximate location")
    func reportsApproximateLocation() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            phone.isLocationApproximate = true
            #expect(!phone.app.isLocationApproximate, "The location is not known yet.")
            try await phone.wait(5)
            #expect(phone.app.isLocationApproximate)
            phone.app.settings.core.fixedLocation = .sanFrancisco
            #expect(!phone.app.isLocationApproximate)
        }
    }

    @Test("observes a fixed place instead of the location, until the user changes that")
    func observesFixedPlace() throws {
        let phone = try SimulatedPhone(location: .denied)
        let place = Coordinate(clampingLatitude: 37.5, longitude: -122)
        try phone.run {
            phone.app.settings.core.fixedLocation = place
            phone.app.showMap()
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.app.scene.value?.area.center == place)
            #expect(phone.app.map.viewport.center == place)
            phone.app.settings.core.fixedLocation = nil
            try await phone.wait(1)
            #expect(phone.app.scene.value == nil)
        }
    }
}
