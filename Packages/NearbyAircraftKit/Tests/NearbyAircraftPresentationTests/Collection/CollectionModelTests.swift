import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Collection on the phone", .onSimulatedPhone)
struct CollectionModelTests {
    /// Flies in a small circle.
    private static func aircraft(
        _ type: ShortCode,
        _ address: UInt32,
        latitude: Degrees = 37.8,
        altitude: Feet = 10_000
    ) -> SimulatedAircraft {
        SimulatedAircraft(
            address: AircraftAddress(rawValue: address),
            callsign: ShortCode("UAL\(address % 1000)"),
            type: type,
            start: Coordinate(clampingLatitude: latitude, longitude: -122.42),
            heading: 0,
            groundSpeed: 100,
            altitude: altitude,
            turnRate: 3
        )
    }

    @Test("has the colors of the season where the user is", arguments: [37.8, -33.9] as [Degrees])
    func knowsSeason(latitude: Degrees) throws {
        let place = Coordinate(clampingLatitude: latitude, longitude: -122.42)
        let sky = SimulatedSky(aircraft: [Self.aircraft("C172", 0xA00001, latitude: latitude)])
        let phone = try SimulatedPhone(location: .known(place), sky: sky)
        try phone.run {
            phone.openApp()
            try await phone.wait(10)
            await phone.app.addSighting(of: AircraftAddress(rawValue: 0xA00001))
            let marks = try #require(phone.app.collection).year.drawing.shapes
            let color = try #require(marks.last { $0.style == .line(width: 1.5) }).color.components
            let month = Calendar(identifier: .gregorian).component(.month, from: phone.app.clock.date)
            let isSummer = (4...9).contains(month) == (latitude > 0)
            #expect((color.x > color.z) == isSummer)
        }
    }

    @Test("contains the types that have come close, and what is missing in the sets")
    func showsOverview() throws {
        let sky = SimulatedSky(aircraft: [Self.aircraft("B744", 0xA00001), Self.aircraft("C172", 0xA00002)])
        let phone = try SimulatedPhone(sky: sky)
        try phone.run {
            #expect(phone.app.collection == nil)
            phone.openApp()
            try await phone.wait(10)
            let collection = try #require(phone.app.collection)
            #expect(Set(collection.entries.map(\.id)) == ["B744", "C172"])
            #expect(collection.entries.allSatisfy { $0.state == .onRadar })
            #expect(collection.sets.count == CollectionSet.allCases.count)
            #expect(collection.sets.map(\.fraction) == collection.sets.map(\.fraction).sorted(by: >))
            #expect(collection.sets.allSatisfy { $0.seenCount == 0 && !$0.isComplete })
            #expect(collection.sets.first { $0.kind == .warbirds }?.entries.allSatisfy { $0.state == .missing } == true)
            #expect(collection.airlines.map(\.code) == ["UAL"])
            #expect(collection.countries.map(\.code) == ["US"])
            // 3 and 1 for the types, 1 for the airline and 2 for the country.
            #expect(collection.points == 7)
            #expect(phone.app.collectionEntry(for: "A388")?.state == .missing)
            #expect(phone.app.collectionEntry(for: "NONE") == nil)
        }
    }

    @Test("shows what the user has gained by seeing an aircraft")
    func addsSighting() throws {
        let sky = SimulatedSky(
            aircraft: [
                Self.aircraft("B744", 0xA00001), Self.aircraft("C172", 0xA00002, latitude: 38.1, altitude: 1000),
            ]
        )
        let phone = try SimulatedPhone(sky: sky)
        let (visible, hidden) = (AircraftAddress(rawValue: 0xA00001), AircraftAddress(rawValue: 0xA00002))
        try phone.run {
            let app = phone.app
            phone.openApp()
            try await phone.wait(10)
            #expect(app.isInView(visible, at: app.clock.now))
            #expect(!app.isInView(hidden, at: app.clock.now))
            let points = try #require(app.collection).points
            await app.addSighting(of: visible)
            guard case .sighting(let sighting, senders: []) = app.page else {
                Issue.record("There is no page.")
                return
            }
            #expect(sighting.type == "B744")
            #expect(sighting.isNewType)
            // What the app observes arrives a moment later.
            try await phone.wait(1)
            let collection = try #require(app.collection)
            #expect(collection.points == points + sighting.points)
            #expect(collection.seenCount == 1)
            #expect(collection.streak == 1)
            #expect(app.dailyTargets.value.filter { $0.solution != nil }.map(\.id) == sighting.targets.map(\.id))

            app.page = nil
            #expect(app.problem == nil)
            await app.addSighting(of: hidden)
            #expect(app.page == nil)
            #expect(app.problem == .notInView)
        }
    }

    @Test("tells the user if an aircraft that they see cannot be stored")
    func reportsLostSighting() throws {
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [Self.aircraft("B744", 0xA00001)]))
        try phone.run {
            let app = phone.app
            phone.openApp()
            try await phone.wait(10)
            try phone.device.folder.setAvailable(false)
            await app.addSighting(of: AircraftAddress(rawValue: 0xA00001))
            #expect(app.problem == .sightingNotStored)
            #expect(app.page == nil)
            try phone.device.folder.setAvailable(true)
            await app.addSighting(of: AircraftAddress(rawValue: 0xA00001))
            #expect(app.page != nil)
        }
    }

    @Test("forgets what the user has not seen after all, also after another launch")
    func removesSighting() throws {
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [Self.aircraft("B744", 0xA00001)]))
        let points = Locked(0)
        try phone.run {
            phone.openApp()
            try await phone.wait(10)
            points.withLock { $0 = phone.app.collection?.points ?? -1 }
            await phone.app.addSighting(of: AircraftAddress(rawValue: 0xA00001))
            try await phone.app.core.photos.setPicture(
                Data("photo".utf8),
                PhotoAlbum.Caption(date: phone.date, aircraft: "N1"),
                of: "B744"
            )
            try await phone.wait(1)
            #expect(phone.app.dailyTargets.value.contains { $0.solution != nil })
        }
        try phone.killApp()
        try phone.run {
            let app = phone.app
            phone.openApp()
            try await phone.wait(1)
            #expect(app.collectionEntry(for: "B744")?.state == .seen)
            try await app.removeSightings(of: "B744")
            try await phone.wait(1)
            #expect(app.collectionEntry(for: "B744")?.state == .onRadar)
            #expect(app.photoCaption(of: "B744") == nil)
            #expect(app.collection?.points == points.value)
            #expect(app.collection?.streak == 0)
            #expect(app.dailyTargets.value.allSatisfy { $0.solution == nil })
            // Nothing happens if they have never seen it.
            try await app.removeSightings(of: "A388")
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("can be found with the search of the phone")
    func isSearchable() throws {
        let sky = SimulatedSky(aircraft: [Self.aircraft("B744", 0xA00001), Self.aircraft("C172", 0xA00002)])
        let phone = try SimulatedPhone(sky: sky)
        try phone.run {
            let app = phone.app
            let cards = await app.cards(of: ["B744", "NONE"])
            #expect(cards.map(\.id) == ["B744"])
            #expect(cards.first?.state == .missing)
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.indexedCards == ["B744": .onRadar, "C172": .onRadar])
            await app.addSighting(of: AircraftAddress(rawValue: 0xA00001))
            try await phone.wait(1)
            #expect(phone.indexedCards == ["B744": .seen, "C172": .onRadar])

            let found = await app.cards(matching: "747")
            #expect(found.count > 3)
            #expect(found.allSatisfy { $0.type.name.contains("747") })
            #expect(found.first { $0.id == "B744" }?.state == .seen)
            #expect(await app.cards(matching: "b744").map(\.id) == ["B744"])
            #expect(await app.collectedCards().map(\.id) == ["B744", "C172"])
        }
    }

    @Test("tells the user when a target of the day comes into view")
    func findsTarget() throws {
        // 40 miles in the south, and 10 degrees above the horizon after about a minute.
        var aircraft = Self.aircraft("B744", 0xA00001, latitude: 37.1, altitude: 35_000)
        (aircraft.groundSpeed, aircraft.turnRate) = (480, 0)
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [aircraft, Self.aircraft("B738", 0xA00002)]))
        try phone.run {
            phone.openApp()
            try await phone.wait(10)
            let app = phone.app
            let now = app.clock.now
            @MainActor func view(_ goal: DailyTarget.Goal) -> UpcomingView? {
                app.upcomingView(for: DailyTarget(goal: goal, difficulty: .medium), after: now)
            }
            #expect(view(.type("B744"))?.track.type == "B744")
            #expect(view(.type("B738"))?.time == now, "It is already in view.")
            #expect(view(.feature(.fourEngines))?.track.type == "B744")
            #expect(view(.type("A388")) == nil)
            // Where a tap on its card leads.
            func page(_ goal: DailyTarget.Goal, _ view: UpcomingView?) -> AppModel.Page? {
                DailyTarget(goal: goal, difficulty: .medium).page(view)
            }
            #expect(page(.feature(.fourEngines), view(.type("B744"))) == .aircraft(AircraftAddress(rawValue: 0xA00001)))
            #expect(page(.type("A388"), nil) == .card("A388"))
            #expect(page(.feature(.helicopter), nil) == nil, "There is nothing to show.")
        }
    }
}
