import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Live Activity", .onSimulatedPhone)
struct LiveActivityTests {
    private let phone: SimulatedPhone

    init() throws {
        phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [.approaching("DEN 16R", callsign: "UAL1")]))
    }

    @MainActor
    private func follow(_ flight: String) async throws {
        phone.openApp()
        #expect(try await phone.app.core.follower.follow(flight))
        try await phone.wait(15)
    }

    /// Returns an aircraft that flies straight to the user.
    private static func aircraft(
        _ address: AircraftAddress = .test,
        callsign: ShortCode = "UAL1",
        milesToTheSouth distance: NauticalMiles
    ) -> SimulatedAircraft {
        SimulatedAircraft(
            address: address,
            callsign: callsign,
            start: LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: 0, y: -distance)),
            heading: 0,
            groundSpeed: 480,
            altitude: 35_000
        )
    }

    /// Lets only one aircraft fly.
    @MainActor
    private func showAircraft(milesToTheSouth distance: NauticalMiles) {
        phone.device.network.sky.aircraft = [Self.aircraft(milesToTheSouth: distance)]
    }

    @Test("shows the followed flight until it has landed, and then the result")
    func showsFlight() throws {
        try phone.run { [phone] in
            phone.openApp()
            #expect(await phone.app.followFlight("UAL1") != nil)
            try await phone.wait(15)
            #expect(phone.app.isFollowing(.test))
            let activity = try #require(phone.activities[.test])
            #expect(activity.name == "UAL1")
            #expect(activity.status == .airborne)
            #expect(activity.landing?.runway == "DEN 16R")

            try await phone.wait(185)
            phone.device.network.sky.aircraft = []
            try await phone.wait(960)
            #expect(phone.activities.isEmpty)
            #expect(phone.endedActivities[.test]?.status == .landed)
            #expect(!phone.app.isFollowing(.test))
            #expect(phone.notifiedLandings == ["UAL1"])
        }
    }

    @Test("tells the user when the aircraft comes into view, and reminds them a minute before")
    func announcesView() throws {
        try phone.run { [phone] in
            // 10 degrees above the horizon after about three minutes.
            showAircraft(milesToTheSouth: 60)
            phone.openApp()
            try await phone.wait(5)
            await phone.app.follow(.test)
            try await phone.wait(15)
            let appearance = try #require(phone.activities[.test]?.appearance)
            #expect((120...300).contains(appearance.date.timeIntervalSince(phone.date)))
            #expect(abs(signedDegrees(appearance.azimuth - 180)) < 2)
            let reminder = try #require(phone.lookUpNotification)
            #expect(reminder.flight == "UAL1")
            #expect(abs(reminder.date.timeIntervalSince(appearance.date) + 60) < 16)

            try await phone.wait(appearance.date.timeIntervalSince(phone.date) + 15)
            #expect(phone.app.isInView(.test, at: phone.app.clock.now))
            #expect(phone.activities[.test]?.appearance == nil)
            await phone.app.stopFollowing()
            try await phone.wait(1)
            #expect(phone.lookUpNotification == nil)
        }
    }

    @Test("also follows a flight that cannot be stored, and the user reads that it will be lost")
    func reportsUnstoredFlight() throws {
        try phone.run { [phone] in
            let app = phone.app
            phone.device.network.sky.aircraft = [Self.aircraft(milesToTheSouth: 20)]
            phone.openApp()
            try await phone.wait(5)
            try phone.device.folder.setAvailable(false)
            phone.isStorageFull = true
            await app.follow(.test)
            #expect(app.problem == .changeNotStored)
            #expect(app.isFollowing(.test))
            app.problem = nil
            await app.stopFollowing()
            #expect(app.problem == .changeNotStored)
            app.problem = nil
            #expect(await app.followFlight("UAL1")?.name == "UAL1")
            #expect(app.problem == .changeNotStored)
            try phone.device.folder.setAvailable(true)
        }
    }

    @Test("does not remind the user of a flight any more when they follow another one that is almost in view")
    func replacesReminder() throws {
        try phone.run { [phone] in
            let next = AircraftAddress(rawValue: 0xA00002)
            phone.device.network.sky.aircraft = [
                Self.aircraft(milesToTheSouth: 60), Self.aircraft(next, callsign: "UAL2", milesToTheSouth: 39),
            ]
            phone.openApp()
            try await phone.wait(5)
            await phone.app.follow(.test)
            try await phone.wait(5)
            #expect(phone.lookUpNotification?.flight == "UAL1")
            await phone.app.follow(next)
            try await phone.wait(1)
            #expect(!phone.app.isInView(next, at: phone.app.clock.now))
            #expect(phone.lookUpNotification == nil)
        }
    }

    @Test("moves to another place at once when the user chooses it")
    func followsPlace() throws {
        try phone.run { [phone] in
            showAircraft(milesToTheSouth: 60)
            phone.openApp()
            try await phone.wait(5)
            await phone.app.follow(.test)
            try await phone.wait(15)
            #expect(phone.lookUpNotification != nil)
            // Before the next update of the flight.
            phone.app.settings.core.fixedLocation = Coordinate(clampingLatitude: 40.7, longitude: -74)
            try await phone.wait(1)
            #expect(phone.lookUpNotification == nil)
            #expect(try #require(phone.activities[.test]).appearance == nil)
        }
    }

    @Test("counts down all the time while an aircraft crosses a large area", arguments: [25, 50, 100])
    func predictsViewInLargeArea(radius: Int) throws {
        try phone.run { [phone] in
            showAircraft(milesToTheSouth: 105)
            phone.app.settings.core.radius = radius
            phone.openApp()
            try await phone.wait(5)
            #expect(await phone.app.followFlight("UAL1") != nil)
            try await phone.wait(15)
            let first = try #require(phone.activities[.test]?.appearance?.date)
            #expect((8 * 60...10 * 60).contains(first.timeIntervalSince(phone.date)))
            while phone.date < first - 90 {
                try await phone.wait(15)
                let date = try #require(phone.activities[.test]?.appearance?.date)
                #expect(abs(date.timeIntervalSince(first)) < 60)
                #expect(phone.lookUpNotification != nil)
            }
        }
    }

    @Test(
        "asks for the permission to remind the user when they open the app after they have followed a flight with Siri"
    )
    func asksAfterSiri() throws {
        try phone.run { [phone] in
            showAircraft(milesToTheSouth: 100)
            _ = await phone.app.findClosestAircraft()
            #expect(await phone.app.followFlight("UAL1") != nil)
            #expect(!phone.hasAskedForNotifications)
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.hasAskedForNotifications)
            #expect(phone.lookUpNotification != nil)
        }
    }

    @Test("forgets the reminder of an earlier launch")
    func removesOldReminder() throws {
        try phone.run { [phone] in
            showAircraft(milesToTheSouth: 100)
            phone.openApp()
            try await phone.wait(5)
            #expect(await phone.app.followFlight("UAL1") != nil)
            try await phone.wait(15)
            #expect(phone.lookUpNotification != nil)
        }
        try phone.killApp()
        try phone.run { [phone] in
            await phone.app.stopFollowing()
            #expect(phone.lookUpNotification == nil)
        }
    }

    @Test("begins and ends without opening the app")
    func worksInBackground() throws {
        try phone.run { [phone] in
            let app = phone.app
            _ = await app.findClosestAircraft()
            phone.isRunningActivityIntent = true
            await app.follow(.test)
            #expect(phone.activities[.test]?.name == "UAL1")
            #expect(phone.takeScheduledRefresh())
            await app.stopFollowing()
            #expect(phone.activities.isEmpty)
            #expect(!phone.takeScheduledRefresh())
            let flight = await app.followFlight("United 1")
            #expect(flight?.status == .airborne)
            #expect(flight?.fullName == "United Airlines 1")
            #expect(phone.activities[.test]?.name == "UAL1")
            #expect(await app.followFlight("?") == nil)
            // It is not known what flies there.
            await app.follow(AircraftAddress(rawValue: 0xA00009))
            #expect(app.core.follower.flight.value?.name == "A00009")
            #expect(app.core.follower.flight.value?.fullName == "A00009")
            let areDatabasesClosed = try phone.device.areDatabasesClosed
            #expect(areDatabasesClosed)
        }
        try phone.killApp()
        try phone.run { [phone] in
            await phone.app.stopFollowing()
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.app.followedFlight.value == nil)
        }
    }

    @Test("disappears if the flight has landed while iOS had terminated the app")
    func endsAfterRestart() throws {
        try phone.run { [phone] in
            try await follow("UAL1")
            #expect(phone.activities[.test] != nil)
        }
        try phone.killApp()
        phone.device.network.sky.aircraft = []
        try phone.run { [phone] in
            try await phone.wait(1800)
            phone.openApp()
            try await phone.wait(30)
            #expect(phone.app.followedFlight.value?.status == .presumablyLanded)
            #expect(phone.activities.isEmpty)
        }
    }

    @Test("does not come back after the user has removed it, also after a restart")
    func staysDismissed() throws {
        try phone.run { [phone] in
            try await follow("UAL1")
            phone.dismissLiveActivities()
            try await phone.wait(30)
            #expect(phone.activities.isEmpty)
            phone.leaveApp()
            try await phone.wait(5)
        }
        try phone.killApp()
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(30)
            #expect(phone.app.isFollowing(.test))
            #expect(phone.activities.isEmpty)
        }
    }

    @Test(
        "begins again if the phone has ended it during a long flight, unless the user has removed it",
        arguments: [true, false],
        [9, 13]
    )
    func outlivesLongFlight(isRemoved: Bool, duration: Double) throws {
        try phone.run { [phone] in
            let start = Coordinate(clampingLatitude: 20, longitude: -160)
            phone.device.network.sky.aircraft = [
                SimulatedAircraft(
                    address: .test,
                    callsign: "SIA31",
                    start: start,
                    heading: 270,
                    groundSpeed: 480,
                    altitude: 36_000
                )
            ]
            try await follow("SQ 31")
            #expect(phone.activities.count == 1)
            phone.leaveApp()
            try await phone.wait(3600)
            if isRemoved { phone.dismissLiveActivities() }
            await phone.app.refreshInBackground()
            try await phone.wait((duration - 1) * 3600)
            #expect(phone.liveActivities.isEmpty)
            phone.openApp()
            try await phone.wait(15)
            #expect(phone.app.isFollowing(.test))
            #expect(phone.liveActivities.count == (isRemoved ? 0 : 1))
        }
    }

    @Test(
        "belongs to the new aircraft if another one takes over the flight, unless the user has removed it before",
        arguments: [true, false]
    )
    func changesAircraft(isRemoved: Bool) throws {
        try phone.run { [phone] in
            let seattle = try #require(Atlas.bundled.airport("SEA"))
            var aircraft = SimulatedAircraft(
                address: .test,
                callsign: "ASA9",
                start: seattle.coordinate,
                heading: 0,
                groundSpeed: 0,
                altitude: 0,
                isOnGround: true
            )
            phone.device.network.sky.aircraft = [aircraft]
            try await follow("AS 9")
            #expect(phone.activities.keys.contains(.test))
            if isRemoved { phone.dismissLiveActivities() }
            try await phone.wait(15)
            aircraft.address = AircraftAddress(rawValue: 0xAB1234)
            phone.device.network.sky.aircraft = [aircraft]
            try await phone.wait(600)
            #expect(Array(phone.activities.keys) == (isRemoved ? [] : [aircraft.address]))
        }
    }

    @Test("remains while the phone is locked after a restart, and is updated afterwards")
    func survivesLockedPhone() throws {
        try phone.run { [phone] in
            try await follow("UAL1")
            #expect(phone.activities.count == 1)
        }
        try phone.killApp()
        try phone.device.folder.setAvailable(false)
        try phone.run { [phone] in
            let old = try #require(phone.activities[.test])
            await phone.app.refreshInBackground()
            #expect(phone.activities[.test] == old)
            #expect(phone.takeScheduledRefresh(), "It is not known yet whether there is something to look for.")
            try phone.device.folder.setAvailable(true)
            await phone.app.refreshInBackground()
            #expect(try #require(phone.activities[.test]) != old)
        }
    }

    @Test("continues after a restart")
    func survivesRestart() throws {
        try phone.run { [phone] in
            try await follow("UAL1")
            #expect(phone.activities.count == 1)
        }
        try phone.killApp()
        try phone.run { [phone] in
            let old = try #require(phone.activities[.test])
            phone.openApp()
            try await phone.wait(30)
            #expect(try #require(phone.activities[.test]) != old)
        }
    }

    @Test("disappears when the user stops following the flight or follows another one")
    func disappears() throws {
        try phone.run { [phone] in
            let other = SimulatedAircraft(
                address: AircraftAddress(rawValue: 0xA00002),
                callsign: "SWA2",
                start: .sanFrancisco,
                heading: 0,
                groundSpeed: 400,
                altitude: 30_000
            )
            phone.device.network.sky.aircraft.append(other)
            try await follow("UAL1")
            try await follow("SWA2")
            #expect(Array(phone.activities.keys) == [other.address])
            #expect(try await phone.app.core.follower.follow("UAL999"))
            try await phone.wait(5)
            #expect(phone.activities.isEmpty, "This flight has not been found yet.")
            try await follow("UAL1")
            try await phone.app.core.follower.stop()
            try await phone.wait(1)
            #expect(phone.activities.isEmpty)
            #expect(phone.endedActivities.isEmpty)
        }
    }

    @Test("is updated while the app is in the background")
    func isUpdatedInBackground() throws {
        try phone.run { [phone] in
            try await follow("UAL1")
            phone.leaveApp()
            try await phone.wait(60)
            let old = try #require(phone.activities[.test])
            await phone.app.refreshInBackground()
            #expect(try #require(phone.activities[.test]).altitude != old.altitude)
        }
    }

    @Test("does not appear if the user has turned Live Activities off, but later if they turn them on")
    func respectsSettings() throws {
        try phone.run { [phone] in
            phone.allowsLiveActivities = false
            try await follow("UAL1")
            #expect(phone.activities.isEmpty)
            phone.allowsLiveActivities = true
            try await phone.wait(15)
            #expect(phone.activities.count == 1)
        }
    }
}
