import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Notifications", .onSimulatedPhone)
struct NotificationTests {
    /// Comes closer than 10 miles to the user after 90 seconds.
    private static let approachingAircraft = SimulatedAircraft(
        address: .test,
        callsign: "SWA1",
        start: LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: 0, y: 20)),
        heading: 180,
        groundSpeed: 400,
        altitude: 20_000
    )
    private static let rule = AlertRule(name: "Close", filter: TrackFilter(), maximumDistance: 10)

    private let phone: SimulatedPhone

    init() throws { phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [Self.approachingAircraft])) }

    @Test("appear once for every alert, also after a restart")
    func appearOnce() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            let isAllowed = try await phone.app.setAlertRule(Self.rule)
            #expect(isAllowed)
            #expect(phone.hasAskedForNotifications)
            try await phone.wait(60)
            #expect(phone.notifiedAlerts == [])
            try await phone.wait(40)
            #expect(phone.notifiedAlerts.map(\.ruleName) == ["Close"])
            #expect(phone.app.alerts.value == phone.notifiedAlerts)
            try await phone.expectOrderlyExit()
        }
        try phone.killApp()
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.app.alerts.value.count == 1)
            #expect(phone.notifiedAlerts.count == 1)
        }
    }

    @Test("appear only once for all aircraft that start to match at the same moment")
    func areCombined() throws {
        try phone.run { [phone] in
            phone.openApp()
            _ = try await phone.app.setAlertRule(AlertRule(name: "All", filter: TrackFilter()))
            try await phone.wait(10)
            phone.device.network.sky = SimulatedSky(count: 5, around: .sanFrancisco, radius: 5, seed: 1)
            try await phone.wait(10)
            #expect(phone.notifications.map(\.count) == [5])
        }
    }

    @Test("appear once for every rule that an aircraft matches")
    func areSeparateForEachRule() throws {
        try phone.run { [phone] in
            phone.openApp()
            for (name, distance) in [("Close", 10), ("Closer", 9), ("Closest", 1)] as [(String, NauticalMiles)] {
                let rule = AlertRule(name: name, filter: TrackFilter(), maximumDistance: distance)
                _ = try await phone.app.setAlertRule(rule)
            }
            try await phone.wait(10)
            phone.leaveApp()
            try await phone.wait(120)
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.notifications.map { $0.map(\.ruleName) } == [["Close"], ["Closer"]])
        }
    }

    @Test("have buttons that show the aircraft in the sky, or follow it")
    func haveActions() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            let app = phone.app
            phone.onOpen(.aircraft(.test), .lookUp)
            #expect(app.isSightShown)
            #expect(app.sight.target == .test)
            phone.onOpen(.aircraft(.test), .follow)
            try await phone.wait(5)
            #expect(!app.isSightShown)
            #expect(app.page == .aircraft(.test))
            #expect(app.isFollowing(.test))
            #expect(phone.activities.keys.contains(.test))
        }
    }

    @Test("also appear while the app is in the background")
    func appearInBackground() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            _ = try await phone.app.setAlertRule(Self.rule)
            try await phone.wait(5)
            phone.leaveApp()
            try await phone.wait(90)
        }
        try phone.killApp()
        try phone.run { [phone] in
            await phone.app.refreshInBackground()
            #expect(phone.notifiedAlerts.count == 1)
            let areDatabasesClosed = try phone.device.areDatabasesClosed
            #expect(areDatabasesClosed)
        }
    }

    @Test("appear in the background even if the user has left the app right after adding the rule")
    func appearAtFirstCheck() throws {
        try phone.run { [phone] in
            _ = await phone.requestNotificationPermission()
            phone.openApp()
            try await phone.wait(5)
            _ = try await phone.app.setAlertRule(Self.rule)
            phone.leaveApp()
            try await phone.wait(90)
            await phone.app.refreshInBackground()
            #expect(phone.notifiedAlerts.count == 1)
        }
    }

    @Test("also appear after the clock of the device was a day ahead")
    func surviveWrongClock() throws {
        try phone.run { [phone] in
            phone.openApp()
            _ = try await phone.app.setAlertRule(Self.rule)
            phone.device.simulation.clock.error = 86_400
            try await phone.wait(120)
            #expect(phone.notifiedAlerts.count == 1)
            phone.device.simulation.clock.error = 0
            var other = Self.approachingAircraft
            (other.address, other.callsign) = (AircraftAddress(rawValue: 0xA00002), "UAL2")
            phone.device.network.sky.aircraft = [other]
            try await phone.wait(120)
            #expect(phone.notifiedAlerts.count == 2)
        }
    }

    @Test("need a refresh in the background only if there is something to look for")
    func requestRefresh() throws {
        try phone.run { [phone] in
            @MainActor
            func isRefreshNeeded() async throws -> Bool {
                phone.openApp()
                try await phone.wait(5)
                phone.leaveApp()
                try await phone.wait(5)
                return phone.takeScheduledRefresh()
            }
            var isNeeded = try await isRefreshNeeded()
            #expect(!isNeeded)
            let count = phone.requestCount
            await phone.app.refreshInBackground()
            #expect(phone.requestCount == count)
            #expect(!phone.takeScheduledRefresh())

            _ = try await phone.app.setAlertRule(Self.rule)
            #expect(try await isRefreshNeeded())
            await phone.app.refreshInBackground()
            #expect(phone.takeScheduledRefresh())
            try await phone.app.core.alerts.removeRule(Self.rule.id)
            isNeeded = try await isRefreshNeeded()
            #expect(!isNeeded)

            #expect(try await phone.app.core.follower.follow("SWA1"))
            #expect(try await isRefreshNeeded())
            try await phone.app.core.follower.stop()
            phone.app.settings.announcesSpaceStation = true
            #expect(try await isRefreshNeeded())
        }
    }

    @Test("need the permission, but the alert is stored without it, too")
    func needPermission() throws {
        try phone.run { [phone] in
            phone.allowsNotifications = false
            let isAllowed = try await phone.app.setAlertRule(Self.rule)
            #expect(!isAllowed)
            try await phone.wait(1)
            #expect(phone.app.alertRules.value == [Self.rule])
        }
    }

    @Test(
        "do not keep the app awake for longer than iOS allows",
        arguments: [.unresponsive, .slow, .unreachable] as [Behavior]
    )
    func respectTimeLimit(behavior: Behavior) throws {
        try phone.run { [phone] in
            phone.openApp()
            phone.app.settings.announcesSpaceStation = true
            _ = try await phone.app.setAlertRule(Self.rule)
            #expect(try await phone.app.core.follower.follow("SWA1"))
            try await phone.wait(5)
            phone.leaveApp()
            try await phone.wait(7200)
            for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = behavior }
            let start = phone.app.clock.now
            await phone.app.refreshInBackground()
            #expect(phone.app.clock.now - start < 28)
            #expect(try phone.device.areDatabasesClosed)
        }
    }

    @Test("are given up when iOS ends the refresh, at any moment", arguments: [0, 0.2, 0.5, 1, 2, 3, 4, 5])
    func stopWithRefresh(after duration: Seconds) throws {
        try phone.run { [phone] in
            phone.openApp()
            _ = try await phone.app.setAlertRule(Self.rule)
            try await phone.wait(5)
            phone.leaveApp()
            try await phone.wait(1200)
            let refresh = phone.startTask { await phone.app.refreshInBackground() }
            try await phone.wait(duration)
            refresh.cancel()
            try await phone.wait(1)
            #expect(try phone.device.areDatabasesClosed)
            #expect(phone.device.simulation.clock.sleeperCount == 0)
        }
    }

    typealias Behavior = SimulatedNetwork.Behavior
}
