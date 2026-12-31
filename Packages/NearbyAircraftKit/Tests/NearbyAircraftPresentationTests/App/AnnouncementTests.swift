import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Announcements", .onSimulatedPhone)
struct AnnouncementTests {
    /// 120 miles in the south, on the way to the user. After ten minutes, it is there again.
    private static let bomber = SimulatedAircraft(
        address: AircraftAddress(rawValue: 0xAE0001),
        callsign: "DOOM1",
        type: "B52",
        start: Coordinate(clampingLatitude: 35.77, longitude: -122.42),
        heading: 0,
        groundSpeed: 480,
        altitude: 35_000
    )
    /// Flies in a small circle.
    private static let airliner = SimulatedAircraft(
        address: .test,
        callsign: "UAL1",
        start: .sanFrancisco,
        heading: 90,
        groundSpeed: 100,
        altitude: 5000,
        turnRate: 3
    )

    /// Flies past at supersonic speed.
    private static let fighter = SimulatedAircraft(
        address: AircraftAddress(rawValue: 0xAE0002),
        callsign: "NASA1",
        type: "X59",
        start: Coordinate(clampingLatitude: 37.3, longitude: -122.42),
        heading: 0,
        groundSpeed: 850,
        altitude: 45_000
    )

    private func makePhone(_ aircraft: [SimulatedAircraft] = [bomber, airliner]) throws -> SimulatedPhone {
        try SimulatedPhone(sky: SimulatedSky(aircraft: aircraft))
    }

    /// Waits for the next announcement.
    @MainActor
    private static func announcement(on phone: SimulatedPhone, within seconds: Int = 30) async throws -> Announcement? {
        for _ in 0..<seconds {
            if let announcement = phone.app.announcement { return announcement }
            try await phone.wait(1)
        }
        return nil
    }

    /// Lets another announcement be in the way of everything else.
    @MainActor
    private static func occupy(_ phone: SimulatedPhone, for seconds: Int) async throws {
        let type = try #require(Atlas.bundled.aircraftType("B738"))
        for _ in 0..<seconds {
            phone.app.announcement = .newTypes([type])
            try await phone.wait(1)
        }
    }

    @Test("tell the user about types that are new in the collection, but only once")
    func announceNewTypes() throws {
        let phone = try makePhone([Self.airliner])
        try phone.run {
            phone.openApp()
            guard case .newTypes(let types) = try await Self.announcement(on: phone) else {
                Issue.record("There is no announcement.")
                return
            }
            #expect(types.map(\.code) == ["B738"])
            try await phone.wait(7)
            #expect(phone.app.announcement == nil, "It disappears by itself.")
            let second = try await Self.announcement(on: phone)
            #expect(second == nil)
        }
        try phone.killApp()
        try phone.run {
            phone.openApp()
            let announcement = try await Self.announcement(on: phone)
            #expect(announcement == nil, "The type is known from the last launch.")
        }
    }

    @Test("do not mention the sun unless the user wants that, because nobody may look at it")
    func protectEyes() throws {
        // The simulated day begins at noon. After a minute, this airliner is in front of the sun.
        let sun = CelestialBody.sun.position(from: .sanFrancisco, at: Date(timeIntervalSince1970: 1_798_315_260))
        let elevation = Atlas.bundled.runways(around: .sanFrancisco, radius: 45).groundElevation
        let distance = (35_000 - elevation) / feetPerNauticalMile / tan(sun.elevation * radiansPerDegree)
        let azimuth = sun.azimuth * radiansPerDegree
        let start = LocalPoint(x: sin(azimuth) * distance - 7.5, y: cos(azimuth) * distance)
        var airliner = Self.airliner
        (airliner.groundSpeed, airliner.altitude, airliner.turnRate) = (450, 35_000, 0)
        airliner.start = LocalProjection(center: .sanFrancisco).coordinate(of: start)
        for isAllowed in [false, true] {
            let phone = try makePhone([airliner])
            try phone.run {
                phone.app.settings.showsSunCrossings = isAllowed
                phone.openApp()
                try await phone.wait(5)
                let scene = try #require(phone.app.scene.value)
                let now = phone.app.clock.now
                #expect(scene.celestialCrossings(after: now, phone.app.clock).map(\.body) == [.sun])
                let crossings = phone.app.celestialCrossings(in: scene, after: now)
                #expect(crossings.map(\.body) == (isAllowed ? [.sun] : []))
                var isAnnounced = false
                for _ in 0..<60 {
                    if case .crossing = phone.app.announcement { isAnnounced = true }
                    try await phone.wait(1)
                }
                #expect(isAnnounced == isAllowed)
            }
        }
    }

    @Test("wait for each other")
    func areShownInTurn() throws {
        let phone = try makePhone([])
        try phone.run {
            let app = phone.app
            let announcements = ["B52", "B738", "DC3"].compactMap { Atlas.bundled.aircraftType($0) }.map {
                Announcement.newTypes([$0])
            }
            for announcement in announcements { app.core.environment.startMainTask { await app.show(announcement) } }
            var shown: [Announcement.ID: Int] = [:]
            for _ in 0..<25 {
                try await phone.wait(1)
                if let id = app.announcement?.id { shown[id, default: 0] += 1 }
            }
            #expect(shown.count == 3)
            #expect(shown.values.allSatisfy { (5...7).contains($0) }, "\(shown)")

            // Whoever opens one does not have to wait for the next.
            for announcement in announcements { app.core.environment.startMainTask { await app.show(announcement) } }
            for _ in 0..<3 {
                try await phone.wait(1)
                app.open(try #require(app.announcement))
            }
            try await phone.wait(1)
            #expect(app.announcement == nil)
        }
    }

    @Test("mention an event only once, also if it goes on when the user opens the app again")
    func announceEventsOnce() throws {
        let phone = try makePhone([Self.fighter])
        @MainActor
        func announcedEvents(for seconds: Int) async throws -> Set<Announcement.ID> {
            var ids: Set<Announcement.ID> = []
            for _ in 0..<seconds {
                if let announcement = phone.app.announcement, case .event(let event) = announcement {
                    #expect(event.kind == .supersonic)
                    ids.insert(announcement.id)
                }
                try await phone.wait(1)
            }
            return ids
        }
        try phone.run {
            phone.openApp()
            #expect(try await announcedEvents(for: 120).count == 1)
            phone.leaveApp()
            try await phone.wait(20)
            phone.openApp()
            #expect(try #require(phone.app.nearbyEvents).current.count == 1)
            #expect(try await announcedEvents(for: 60).isEmpty)
        }
    }

    @Test("come again if the user has left the app before they were visible")
    func surviveInterruption() throws {
        let phone = try makePhone([Self.bomber])
        try phone.run {
            phone.openApp()
            try await Self.occupy(phone, for: 60)
            #expect(!phone.app.core.expectedViews.value.isEmpty)
            phone.leaveApp()
            try await phone.wait(5)
            phone.app.announcement = nil
            phone.openApp()
            guard case .expectedView(let view) = try await Self.announcement(on: phone) else {
                Issue.record("The user never gets to know it.")
                return
            }
            #expect(view.track.type == "B52")
        }
    }

    @Test("make room for the next one when the user pushes them away")
    func dismiss() throws {
        let phone = try makePhone([Self.bomber])
        try phone.run {
            phone.openApp()
            try await Self.occupy(phone, for: 60)
            phone.app.dismissAnnouncement()
            #expect(phone.app.announcement == nil)
            #expect(phone.app.page == nil)
            guard case .expectedView = try await Self.announcement(on: phone) else {
                Issue.record("The next one does not come.")
                return
            }
        }
    }

    @Test("do not come any more if a pause of the app was too long")
    func expire() throws {
        let phone = try makePhone([Self.bomber, Self.fighter])
        try phone.run {
            phone.openApp()
            try await Self.occupy(phone, for: 120)
            #expect(!phone.app.core.expectedViews.value.isEmpty)
            #expect(try #require(phone.app.nearbyEvents).current.count == 1)
            phone.leaveApp()
            for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = .unreachable }
            try await phone.wait(300)
            phone.app.announcement = nil
            phone.openApp()
            let announcement = try await Self.announcement(on: phone)
            #expect(announcement == nil)
            #expect(try #require(phone.app.nearbyEvents).current.isEmpty)
        }
    }

    @Test("open what they are about")
    func openPages() throws {
        let phone = try makePhone()
        try phone.run {
            let app = phone.app
            let types = ["B52", "B738"].compactMap { Atlas.bundled.aircraftType($0) }
            // The user sees the announcement also in the sight, which has to make way.
            app.openSight()
            app.open(.newTypes(Array(types.prefix(1))))
            #expect(!app.isSightShown)
            #expect(app.page == .card("B52"))
            app.open(.newTypes(types))
            #expect(app.page == nil)
            #expect(app.tab == .collection)
        }
    }

    @Test("tell the user about a rare type before it comes into view, once a day")
    func announceExpectedView() throws {
        let phone = try makePhone([Self.bomber])
        try phone.run {
            phone.openApp()
            guard case .expectedView(let view) = try await Self.announcement(on: phone) else {
                Issue.record("There is no announcement.")
                return
            }
            #expect(view.track.type == "B52")
            #expect(phone.app.expectedNewTypes(after: phone.app.clock.now).map(\.track.type) == ["B52"])
            phone.app.open(.expectedView(view))
            #expect(phone.app.page == .aircraft(view.id))
            phone.leaveApp()
            phone.openApp()
            let second = try await Self.announcement(on: phone)
            #expect(second == nil)
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("reach the user in the background if they want that")
    func notify() throws {
        let phone = try makePhone([Self.airliner])
        try phone.run {
            let app = phone.app
            phone.openApp()
            try await phone.wait(5)
            phone.leaveApp()
            try await phone.wait(5)
            #expect(!phone.takeScheduledRefresh())
            app.settings.announcesNewTypes = true
            try await phone.wait(5)
            phone.device.network.sky = SimulatedSky(aircraft: [Self.bomber, Self.airliner])
            for _ in 0..<2 {
                await app.refreshInBackground()
                #expect(phone.takeScheduledRefresh())
            }
            #expect(phone.notifiedViews.map(\.track.type) == ["B52"])
            // On the next day, it is worth another notification.
            phone.device.simulation.clock.error += 86_400
            await app.refreshInBackground()
            #expect(phone.notifiedViews.count == 2)
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("are turned off again if the user does not allow notifications")
    func needPermission() throws {
        let phone = try makePhone()
        try phone.run {
            phone.allowsNotifications = false
            phone.app.settings.announcesNewTypes = true
            try await phone.wait(5)
            #expect(!phone.app.settings.announcesNewTypes)
            #expect(phone.app.isNotificationPermissionMissing)
        }
    }

    @Test("tell the user about an event in the neighborhood")
    func announceEvent() throws {
        // Two aircraft close together at the same speed are a formation.
        let pair = (0..<2).map { index in
            SimulatedAircraft(
                address: AircraftAddress(rawValue: UInt32(0xAE0010 + index)),
                callsign: ShortCode("VIPER\(index + 1)"),
                type: "F16",
                start: Coordinate(clampingLatitude: 37.6 + 0.003 * Double(index), longitude: -122.6),
                heading: 45,
                groundSpeed: 350,
                altitude: 15_000,
                isMilitary: true
            )
        }
        let phone = try makePhone(pair)
        try phone.run {
            phone.openApp()
            var kinds: [SkyEvent.Kind] = []
            for _ in 0..<240 {
                if case .event(let event) = phone.app.announcement, kinds.last != event.kind {
                    kinds.append(event.kind)
                }
                try await phone.wait(1)
            }
            #expect(kinds == [.formation])
        }
    }
}
