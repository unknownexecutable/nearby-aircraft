import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Announcement of the Space Station", .onSimulatedPhone)
struct SpaceStationAnnouncementTests {
    private let phone: SimulatedPhone

    init() throws { phone = try SimulatedPhone() }

    @Test("appears ten minutes before the next pass, until the user turns it off")
    func appearsBeforePass() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.spaceStationNotification == nil)
            phone.app.settings.announcesSpaceStation = true
            try await phone.wait(5)
            let notification = try #require(phone.spaceStationNotification)
            #expect(notification.date == notification.pass.start.date - 600)
            #expect(notification.date > phone.date)
            phone.app.settings.announcesSpaceStation = false
            try await phone.wait(1)
            #expect(phone.spaceStationNotification == nil)

            phone.allowsNotifications = false
            phone.app.settings.announcesSpaceStation = true
            try await phone.wait(5)
            #expect(!phone.app.settings.announcesSpaceStation)
            #expect(phone.app.isNotificationPermissionMissing)
            #expect(phone.spaceStationNotification == nil)
        }
    }

    @Test("disappears where the Space Station is never visible")
    func disappears() throws {
        try phone.run { [phone] in
            phone.openApp()
            phone.app.settings.announcesSpaceStation = true
            try await phone.wait(5)
            #expect(phone.spaceStationNotification != nil)
            phone.leaveApp()
            phone.location = .known(Coordinate(clampingLatitude: 80, longitude: 15))
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.spaceStationNotification == nil)
        }
    }

    @Test("does not appear if the user has turned it off while the orbit was loaded")
    func respectsLatestSetting() throws {
        phone.device.network[.orbits] = .slow
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            phone.app.settings.announcesSpaceStation = true
            // The user needs two seconds to allow notifications.
            try await phone.wait(2.5)
            #expect(!phone.device.network.requests(to: .orbits).isEmpty)
            #expect(phone.spaceStationNotification == nil)
            phone.app.settings.announcesSpaceStation = false
            try await phone.wait(10)
            #expect(phone.spaceStationNotification == nil)
        }
    }

    @Test("appears as soon as the device is online again")
    func appearsAfterOutage() throws {
        phone.device.network[.orbits] = .unreachable
        try phone.run { [phone] in
            phone.openApp()
            phone.app.settings.announcesSpaceStation = true
            phone.network.send(NetworkState(isOnline: false, dataUsage: .unrestricted))
            try await phone.wait(30)
            #expect(phone.spaceStationNotification == nil)
            phone.device.network[.orbits] = .normal
            phone.network.send(NetworkState(isOnline: true, dataUsage: .unrestricted))
            try await phone.wait(5)
            #expect(phone.spaceStationNotification != nil)
        }
    }

    @Test("is renewed in the background, where the current location is unknown")
    func isRenewedInBackground() throws {
        try phone.run { [phone] in
            phone.openApp()
            phone.app.settings.announcesSpaceStation = true
            try await phone.wait(5)
            let pass = try #require(phone.spaceStationNotification?.pass)
            phone.leaveApp()
            // A pass takes a few minutes.
            try await phone.wait(pass.start.date.timeIntervalSince(phone.date) + 1200)
        }
        try phone.killApp()
        try phone.run { [phone] in
            let old = try #require(phone.spaceStationNotification?.pass)
            await phone.app.refreshInBackground()
            #expect(try #require(phone.spaceStationNotification?.pass).start.date > old.start.date)
        }
    }

    @Test("leads to a page that shows the pass, and the next one after its end")
    func leadsToPage() throws {
        try phone.run { [phone] in
            phone.openApp()
            phone.app.settings.announcesSpaceStation = true
            try await phone.wait(5)
            let pass = try #require(phone.spaceStationNotification?.pass)
            phone.app.open(.spaceStation)
            #expect(phone.app.page == .spaceStation)

            var forecasts = phone.app.core.spaceStationForecasts().makeAsyncIterator()
            guard case .pass(let current) = await forecasts.next() else {
                Issue.record("There is no pass.")
                return
            }
            // The page knows the location a little less exactly.
            #expect(abs(current.start.date.timeIntervalSince(pass.start.date)) < 30)
            // The test would take minutes with all the traffic until then.
            phone.leaveApp()
            // Until its end, the pass is calculated again with newer orbits.
            var following = current
            while following.start.date < current.end.date + 600, case .pass(let pass) = await forecasts.next() {
                following = pass
            }
            #expect(following.start.date > current.end.date + 600)
            #expect(phone.date > current.end.date)
        }
    }

    @Test("has a page that shows the pass over the place where the user is now")
    func followsUser() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            var forecasts = phone.app.core.spaceStationForecasts().makeAsyncIterator()
            guard case .pass(let old) = await forecasts.next() else {
                Issue.record("There is no pass.")
                return
            }
            let arrival = phone.date
            phone.location = .known(Coordinate(clampingLatitude: 40.7, longitude: -74))
            let new = await forecasts.next()
            #expect(new != .pass(old))
            #expect(phone.date.timeIntervalSince(arrival) < 60)
        }
    }

    @Test("has a page that shows the pass as soon as there is a connection")
    func waitsForConnection() throws {
        phone.device.network[.orbits] = .unreachable
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            var forecasts = phone.app.core.spaceStationForecasts().makeAsyncIterator()
            #expect(await forecasts.next() == .unknown)
            phone.device.network[.orbits] = .normal
            try await phone.wait(60)
            guard case .pass = await forecasts.next() else {
                Issue.record("There is no pass.")
                return
            }
        }
    }
}
