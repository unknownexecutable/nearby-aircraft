import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Shared scope", .onSimulatedPhone)
struct ScopeCallTests {
    private static let losAngeles = Coordinate(clampingLatitude: 33.9416, longitude: -118.4085)
    private let phone: SimulatedPhone

    init() throws {
        phone = try SimulatedPhone(sky: SimulatedSky(count: 80, around: Self.losAngeles, radius: 40, seed: 5))
    }

    /// A call that a friend in Los Angeles has started.
    @MainActor
    private func call(isHost: Bool = false, _ sent: Locked<[SharedScope]> = Locked([])) -> ScopeCall {
        let area = CoverageArea(center: isHost ? .sanFrancisco : Self.losAngeles, radius: 50)
        return ScopeCall(SharedScope(area: area, range: 10, author: UUID()), isHost: isHost) { scope in
            sent.withLock { $0.append(scope) }
        } onLeave: {
        }
    }

    @Test("shows the sky of the friend, which is not part of the user's collection")
    func visits() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            phone.show(.settings)
            phone.onScopeCall(call())
            try await phone.wait(20)
            let app = phone.app
            #expect(app.page == nil)
            let snapshot = try #require(app.scopeSnapshot(at: app.clock.now))
            #expect(snapshot.background.contents.location == Self.losAngeles)
            #expect(try #require(snapshot.scene).flights.count > 10)
            #expect(app.scope.range == 10)
            #expect(try #require(app.core.collection.contents.value).cards.isEmpty)
            #expect(app.spottedToday.value.aircraftCount == 0)
            let scene = try #require(app.core.scene.value)
            let visible = try #require(scene.flights.first { scene.isInView($0, at: app.clock.now) }).id
            #expect(!app.isInView(visible, at: app.clock.now), "The user is somewhere else.")
            await app.addSighting(of: visible)
            #expect(app.problem == .notInView)
            guard case .visitingFriend = await app.findClosestAircraft() else { throw Unexpected() }
            guard case .visitingFriend = await app.findHeardAircraft() else { throw Unexpected() }
            #expect(app.ownScene == nil)
            #expect(await app.core.heardAircraft() == nil)
            #expect(await app.nearbySummaries().isEmpty)
            // All targets of the day together fit to many of the aircraft.
            #expect(app.dailyTargets.value.allSatisfy { app.upcomingView(for: $0, after: app.clock.now) == nil })

            // It will be in view there within seconds, but never above the user.
            await app.follow(visible)
            try await phone.wait(15)
            #expect(phone.activities[visible] != nil)
            #expect(phone.activities[visible]?.appearance == nil)
            #expect(phone.lookUpNotification == nil)

            phone.onScopeCall(nil)
            try await phone.wait(5)
            #expect(app.core.observedLocation == .sanFrancisco)
            #expect(app.scope.range == 25)
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("announces only what the user can see themselves")
    func hidesAnnouncementsOfFriend() throws {
        // Flies faster than sound, first to the friend and then to the user.
        let fighter = SimulatedAircraft(
            address: .test,
            callsign: "TEST1",
            type: "X59",
            start: Coordinate(clampingLatitude: 36.7, longitude: -122.42),
            heading: 0,
            groundSpeed: 850,
            altitude: 45_000
        )
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [fighter]))
        try phone.run {
            phone.openApp()
            let area = CoverageArea(center: Coordinate(clampingLatitude: 37, longitude: -122.42), radius: 50)
            let scope = SharedScope(area: area, range: 10, author: UUID())
            for isVisiting in [true, false] {
                phone.onScopeCall(
                    isVisiting
                        ? ScopeCall(scope, isHost: false) { _ in
                        } onLeave: {
                        } : nil
                )
                #expect(phone.app.isVisitingFriend == isVisiting)
                var isAnnounced = false
                for _ in 0..<120 {
                    try await phone.wait(1)
                    if case .event = phone.app.announcement { isAnnounced = true }
                }
                #expect(isAnnounced != isVisiting)
            }
        }
    }

    @Test("does not pretend to know what flies above the user")
    func opensNothingAboutOwnSky() throws {
        try phone.run { [phone] in
            let app = phone.app
            phone.openApp()
            phone.onScopeCall(call())
            try await phone.wait(5)
            for link in [.sight(nil), .sounds, .dayPicture] as [DeepLink] {
                app.open(link)
                #expect(app.problem == .visitingFriend)
                app.problem = nil
            }
            #expect(app.page == nil && !app.isSightShown)
            phone.onScopeCall(nil)
            app.open(.sounds)
            #expect(app.page == .sounds && app.problem == nil)
        }
    }

    @Test("notifies the user of nothing above the friend while the app is not open")
    func looksForNoAlertsAboveFriend() throws {
        try phone.run { [phone] in
            phone.openApp()
            let rule = AlertRule(name: "Close", filter: TrackFilter(), maximumDistance: 40)
            #expect(try await phone.app.setAlertRule(rule))
            phone.onScopeCall(call())
            try await phone.wait(5)
            phone.leaveApp()
            try await phone.wait(5)
            await phone.app.refreshInBackground()
            #expect(phone.notifications.isEmpty)
            #expect(phone.takeScheduledRefresh())
        }
    }

    @Test("shares what the user changes, and follows the others")
    func followsBothWays() throws {
        try phone.run { [phone] in
            phone.openApp()
            let sent = Locked<[SharedScope]>([])
            let call = call(sent)
            phone.onScopeCall(call)
            try await phone.wait(2)
            #expect(sent.value.isEmpty)
            phone.app.scope.zoomIn()
            try await phone.wait(2)
            #expect(sent.value.map(\.range) == [5])
            phone.show(.aircraft(.test))
            try await phone.wait(2)
            #expect(sent.value.last?.selection == .test)
            #expect(sent.value.count == 2)

            let friend = UUID()
            let change = call.scope.changed(by: friend) { ($0.range, $0.selection) = (25, nil) }
            call.receive(change)
            try await phone.wait(2)
            #expect(phone.app.scope.range == 25)
            #expect(phone.app.page == .aircraft(.test))
            #expect(sent.value.count == 2)
            // Whoever joins later gets to know what has changed.
            call.participantCountDidChange(to: 3)
            #expect(sent.value.last == change)
            #expect(sent.value.count == 3)
        }
    }

    @Test("follows the one who shows it when they move")
    func followsHost() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            let sent = Locked<[SharedScope]>([])
            phone.onScopeCall(call(isHost: true, sent))
            try await phone.wait(2)
            // The user observes another radius than the one that was shared.
            #expect(sent.value.map(\.area.radius) == [25])
            #expect(phone.app.visitedArea == nil)
            phone.location = .known(Coordinate(clampingLatitude: 37.8, longitude: -122.4))
            try await phone.wait(2)
            #expect(sent.value.count == 2)
            let center = try #require(sent.value.last?.area.center)
            #expect(center == Coordinate(clampingLatitude: 37.8, longitude: -122.4))
        }
    }

    @Test("moves to the new place of the friend, also on the map")
    func followsFriend() throws {
        try phone.run { [phone] in
            let app = phone.app
            app.showMap()
            phone.openApp()
            let call = call()
            phone.onScopeCall(call)
            try await phone.wait(5)
            #expect(app.map.viewport.center == Self.losAngeles)
            let area = CoverageArea(center: Coordinate(clampingLatitude: 34.2, longitude: -118.36), radius: 25)
            call.receive(call.scope.changed(by: UUID()) { $0.area = area })
            try await phone.wait(5)
            #expect(app.map.viewport.center == area.center)
            #expect(app.scopeSnapshot(at: app.clock.now)?.background.contents.location == area.center)
        }
    }

    @Test("starts with the rounded location of the user, or the user reads that it does not work")
    func starts() throws {
        try phone.run { [phone] in
            await phone.app.startScopeCall()
            #expect(phone.startedScopeCall == nil)
            #expect(phone.app.problem == .scopeNotShown, "Nobody knows yet where the user is.")
            phone.app.problem = nil
            phone.location = .known(Self.losAngeles)
            phone.openApp()
            try await phone.wait(5)
            await phone.app.startScopeCall()
            let scope = try #require(phone.startedScopeCall)
            #expect(
                scope.area == CoverageArea(center: Coordinate(clampingLatitude: 33.94, longitude: -118.41), radius: 25)
            )
            #expect(phone.app.problem == nil)
            phone.refusesScopeCalls = true
            await phone.app.startScopeCall()
            #expect(phone.app.problem == .scopeNotShown)
        }
    }

    @Test("is the same everywhere after two people have changed it at the same time")
    func resolvesConflicts() {
        let start = SharedScope(area: CoverageArea(center: .sanFrancisco, radius: 25), range: 25, author: UUID())
        let (first, second) = (start.changed(by: UUID()) { $0.range = 10 }, start.changed(by: UUID()) { $0.range = 5 })
        #expect(first.isNewer(than: start))
        #expect(second.isNewer(than: start))
        #expect(first.isNewer(than: second) != second.isNewer(than: first))
        #expect(start.changed(by: UUID()) { $0.range = 25 } == start)
    }
}
