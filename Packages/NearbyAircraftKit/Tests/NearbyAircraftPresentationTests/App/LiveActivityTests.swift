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
        #expect(await phone.app.core.follower.follow(flight))
        try await phone.wait(15)
    }

    @Test("shows the followed flight until it has landed, and then the result")
    func showsFlight() throws {
        try phone.run { [phone] in
            try await follow("UAL1")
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
            #expect(await phone.app.core.follower.follow("UAL999"))
            try await phone.wait(5)
            #expect(phone.activities.isEmpty, "This flight has not been found yet.")
            try await follow("UAL1")
            await phone.app.core.follower.stop()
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
