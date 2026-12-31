import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Aircraft collection")
struct AircraftCollectionTests {
    private let folder: TemporaryFolder
    private let environment: CoreEnvironment

    init() throws {
        folder = try TemporaryFolder()
        let clock = SimulatedClock(start: try Date("2026-12-28T20:00:00Z", strategy: .iso8601))
        environment = CoreEnvironment(clock: clock, timeZone: .losAngeles) { Issue.record("\($0)") }
    }

    private func makeCollection() -> AircraftCollection {
        AircraftCollection(
            database: Database(path: folder.path("user.sqlite"), schema: [AircraftCollection.schema]),
            environment: environment
        )
    }

    private func flight(
        _ address: UInt32,
        type: ShortCode,
        callsign: ShortCode = "",
        x: NauticalMiles = 3
    ) -> Flight {
        .test(
            .test(AircraftAddress(rawValue: address)) { ($0.type, $0.callsign) = (type, callsign) },
            from: LocalPoint(x: x, y: 4)
        )
    }

    @Test("knows when the user has last seen the very same aircraft, but not on the same flight")
    func recognizesAircraft() async throws {
        let collection = makeCollection()
        let flights = [flight(1, type: "B738"), flight(2, type: "B738")]
        let now = environment.clock.date
        for (flight, hours) in [(flights[0], 48.0), (flights[0], 30), (flights[0], 1), (flights[1], 24)] {
            let contact = try #require(flight.contact(at: .zero, on: now - hours * 3600))
            _ = try await collection.addSighting(of: flight.track, contact)
        }
        let address = flights[0].track.address
        let date = try #require(try await collection.lastSighting(of: address, before: now))
        #expect(abs(date.timeIntervalSince(now) + 30 * 3600) < 1)
        #expect(try await collection.lastSighting(of: address, before: now - 47 * 3600) == nil)
        #expect(try await collection.lastSighting(of: .test, before: now) == nil)
    }

    @Test("keeps the first aircraft of each type, with the time, the distance and the altitude")
    func recordsFirstContact() async throws {
        let collection = makeCollection()
        await collection.load()
        await collection.record(.test([flight(0xA00001, type: "B738", callsign: "SWA123")]))
        await collection.record(.test([flight(0xA00002, type: "B738"), flight(0xA00003, type: "C172")]))
        let contents = try #require(collection.contents.value)
        #expect(Set(contents.cards.keys) == ["B738", "C172"])
        let contact = try #require(contents.cards["B738"]?.firstContact)
        #expect(contact.name == "SWA123")
        #expect(contact.address.rawValue == 0xA00001)
        #expect(contact.distance == 5)
        #expect(contact.altitude == .feet(5000))
        #expect(contact.date == environment.clock.date)
        #expect(contents.airlines.keys.map(\.string) == ["SWA"])
        #expect(contents.countries.keys.map(\.string) == ["US"])
        #expect(contents.sightingDays.isEmpty)
    }

    @Test("does not grow faster if the user observes a larger area")
    func hasMaximumDistance() async throws {
        let collection = makeCollection()
        await collection.load()
        await collection.record(.test([flight(1, type: "A388", x: 30), flight(2, type: "B744", x: 20)], radius: 100))
        #expect(collection.contents.value?.cards.keys.map(\.string) == ["B744"])
    }

    @Test("ignores types that do not exist, and waits for the type of an aircraft")
    func ignoresUnknownTypes() async throws {
        let collection = makeCollection()
        await collection.load()
        await collection.record(.test([flight(0xA00001, type: ""), flight(0xA00002, type: "ZZZZ")]))
        #expect(collection.contents.value?.cards.isEmpty == true)
        await collection.record(.test([flight(0xA00001, type: "B738")]))
        #expect(collection.contents.value?.cards.count == 1)
    }

    @Test("adds the type of an aircraft that arrives after its callsign")
    func waitsForType() async throws {
        let collection = makeCollection()
        await collection.load()
        for _ in 0..<2 { await collection.record(.test([flight(0xA00001, type: "", callsign: "SWA1")])) }
        #expect(collection.contents.value?.airlines.count == 1)
        await collection.record(.test([flight(0xA00001, type: "B738", callsign: "SWA1")]))
        #expect(collection.contents.value?.cards.count == 1)
    }

    @Test("adds the airline of an aircraft whose callsign arrives after its type")
    func waitsForCallsign() async throws {
        let collection = makeCollection()
        await collection.load()
        for _ in 0..<2 { await collection.record(.test([flight(0xA00001, type: "B738")])) }
        #expect(collection.contents.value?.airlines.isEmpty == true)
        await collection.record(.test([flight(0xA00001, type: "B738", callsign: "SWA123")]))
        #expect(collection.contents.value?.airlines.keys.map(\.string) == ["SWA"])
    }

    @Test("keeps the points for a type that has become more common since then")
    func keepsScarcity() async throws {
        let collection = makeCollection()
        await collection.load()
        await collection.record(.test([flight(1, type: "B738"), flight(2, type: "B52")]))
        let database = Database(path: folder.path("user.sqlite"), schema: [AircraftCollection.schema])
        // As if the atlas had contained other numbers at that time.
        try await database.write { connection in
            try connection.execute("UPDATE card SET scarcity = 2 WHERE type = 'B738'")
            try connection.execute("UPDATE card SET scarcity = 0 WHERE type = 'B52'")
        }
        let next = makeCollection()
        await next.load()
        let cards = try #require(next.contents.value?.cards)
        #expect(cards["B738"]?.scarcity == .rare)
        #expect(cards["B52"]?.scarcity == .veryRare)
    }

    @Test("keeps the first aircraft that the user has seen, and the day")
    func recordsSighting() async throws {
        let collection = makeCollection()
        await collection.load()
        let flights = [flight(0xA00001, type: "B738"), flight(0xA00002, type: "B738"), flight(0xA00003, type: "ZZZZ")]
        await collection.record(.test(flights))
        var points: [Int] = []
        for flight in flights {
            let contact = try #require(flight.contact(at: .zero, on: environment.clock.date))
            points.append(try await collection.addSighting(of: flight.track, contact))
        }
        #expect(points == [2, 0, 0], "Only the first aircraft of the type counts, and there is no type ZZZZ.")
        let contents = try #require(collection.contents.value)
        #expect(contents.cards.count == 1)
        #expect(contents.cards["B738"]?.firstSighting?.address.rawValue == 0xA00001)
        #expect(contents.seenTypes == ["B738"])
        #expect(contents.streak(on: environment.clock.date, in: .losAngeles) == 1)
    }

    @Test("still knows the other aircraft of a type after the user has taken one of them back")
    func removesSightings() async throws {
        let collection = makeCollection()
        await collection.load()
        let flights = [flight(0xA00001, type: "B744"), flight(0xA00002, type: "B744"), flight(0xA00003, type: "ZZZZ")]
        await collection.record(.test(flights))
        let points = try #require(collection.contents.value).points
        var contacts: [AircraftCard.Contact] = []
        for (index, flight) in flights.enumerated() {
            let date = environment.clock.date - Double(3 - index) * 86_400
            let contact = try #require(flight.contact(at: .zero, on: date))
            _ = try await collection.addSighting(of: flight.track, contact)
            contacts.append(contact)
        }
        func streak() -> Int? {
            collection.contents.value?.streak(on: environment.clock.date, in: environment.timeZone)
        }
        #expect(streak() == 3)
        try await collection.removeSighting(contacts[0])
        #expect(collection.contents.value?.cards["B744"]?.firstSighting == contacts[1])
        #expect(streak() == 2)
        let day = LocalDay(contacts[1].date, in: environment.timeZone)
        #expect(try await collection.namesOfSeenAircraft(on: day) == [contacts[1].name])
        try await collection.removeSightings(of: "B744")
        #expect(try await collection.namesOfSeenAircraft(on: day).isEmpty)
        #expect(collection.contents.value?.cards["B744"]?.firstSighting == nil)
        #expect(collection.contents.value?.points == points)
        // The user has still seen the one whose type nobody knows.
        #expect(streak() == 1)
    }

    @Test("remains after the app has been closed, and contains what the widget has found in the meantime")
    func isPersistent() async throws {
        let (app, widget) = (makeCollection(), makeCollection())
        await app.load()
        await app.record(.test([flight(1, type: "B738")]))
        await widget.record(.test([]))
        await widget.record(.test([flight(2, type: "A320"), flight(3, type: "B738")]))
        await app.record(.test([flight(4, type: "A388")]))
        #expect(app.contents.value?.cards.count == 3)

        let next = makeCollection()
        await next.load()
        #expect(next.contents.value == app.contents.value)
        #expect(next.contents.value?.cards["B738"]?.firstContact.address.rawValue == 1)
    }
}

@Suite("Daily targets")
struct DailyTargetsTests {
    private let folder: TemporaryFolder
    private let clock: SimulatedClock

    init() throws {
        folder = try TemporaryFolder()
        clock = SimulatedClock(start: try Date("2026-12-28T20:00:00Z", strategy: .iso8601))
    }

    private func makeTargets(
        logError: @escaping @Sendable (String) -> Void = { Issue.record("\($0)") }
    ) -> DailyTargets {
        DailyTargets(
            database: Database(
                path: folder.path("user.sqlite"),
                schema: [SQLiteConnection.valueTable + ";" + DailyTargets.schema]
            ),
            environment: CoreEnvironment(clock: clock, timeZone: .losAngeles, logError: logError)
        )
    }

    /// All of these are in view, one mile from the user and 5,000 feet above them.
    ///
    /// - Parameter age: How long ago they were received.
    private func scene(_ types: [ShortCode], age: Seconds = 0) -> SkyScene {
        .test(
            types.enumerated().map { index, type in
                .test(
                    .test(AircraftAddress(rawValue: UInt32(index + 1)), after: -age) {
                        ($0.type, $0.callsign) = (type, ShortCode("UAL\(index)"))
                    },
                    from: LocalPoint(x: 0, y: 1)
                )
            }
        )
    }

    @Test("are the same for the whole day, also after the app has been closed")
    func areStable() async {
        let targets = makeTargets()
        await targets.load()
        #expect(targets.targets.value.isEmpty)
        await targets.record(scene(["B738", "B738", "A388", "GLF5"]), seenTypes: [])
        let chosen = targets.targets.value
        #expect(chosen.count == 3)
        await targets.record(scene(["C172"]), seenTypes: [])
        #expect(targets.targets.value == chosen)

        let next = makeTargets()
        await next.load()
        #expect(next.targets.value == chosen)
        clock.error += 86_400
        let tomorrow = makeTargets()
        await tomorrow.load()
        #expect(tomorrow.targets.value.isEmpty)
        await tomorrow.record(scene(["B738"]), seenTypes: [])
        #expect(tomorrow.targets.value.count == 3)
        #expect(tomorrow.targets.value != chosen)
    }

    @Test("are the same for the whole day, even if the storage was not available when the app was launched")
    func surviveLockedPhone() async throws {
        let targets = makeTargets()
        await targets.record(scene(["B738", "B738", "A388", "GLF5"]), seenTypes: [])
        try folder.setAvailable(false)
        let errorCount = Locked(0)
        let next = makeTargets { _ in errorCount.withLock { $0 += 1 } }
        await next.load()
        #expect(next.targets.value.isEmpty)
        #expect(errorCount.value == 1)
        try folder.setAvailable(true)
        await next.record(scene(["C172"]), seenTypes: [])
        #expect(next.targets.value == targets.targets.value)
    }

    @Test("contain a hard one from the first day on")
    func beginWithHardTarget() async throws {
        for (types, day) in [(["B738", "B738", "DC3"], 0), (["B738", "A320"], 1), (["B52", "B744"], 2)] {
            clock.error = Double(day) * 86_400
            let targets = makeTargets()
            await targets.record(scene(types.map { ShortCode($0) }), seenTypes: [])
            let hard = try #require(targets.targets.value.first { $0.difficulty == .hard })
            switch hard.goal {
            case .newRareType: break
            case .type(let code): #expect(try #require(Atlas.bundled.aircraftType(code)).scarcity >= .rare)
            default: Issue.record("\(hard)")
            }
        }
    }

    @Test("come from what has been in view on the days before")
    func useStatistics() async throws {
        let targets = makeTargets()
        var goals: Set<DailyTarget.Goal> = []
        // The 747 comes every second day, and the 737 every day.
        for day in 0..<40 {
            await targets.record(scene(day.isMultiple(of: 2) ? ["B738", "B744"] : ["B738"]), seenTypes: ["B738"])
            if day >= 10 { goals.insert(try #require(targets.targets.value.first { $0.difficulty == .medium }).goal) }
            clock.error += 86_400
        }
        #expect(goals.isSuperset(of: [.type("B744")]))
        #expect(!goals.contains(.type("B738")), "It is in view every day.")
    }

    @Test("do not come from aircraft that were not received any more")
    func ignoreOldReports() async {
        let targets = makeTargets()
        for day in 0..<20 {
            await targets.record(scene(["B738"]), seenTypes: ["B738"])
            #expect(!targets.targets.value.contains { $0.goal == .type("B744") })
            // Nobody knows whether the 747 has come into view.
            if day.isMultiple(of: 2) { await targets.record(scene(["B744"], age: 100), seenTypes: ["B738"]) }
            clock.error += 86_400
        }
    }

    @Test("are reached only once")
    func areReachedOnce() async throws {
        let targets = makeTargets()
        await targets.record(scene(["B738"]), seenTypes: [])
        let track = Track(.test { ($0.type, $0.callsign, $0.altitude) = ("A388", "UAE1", .feet(39_000)) })
        let first = try await targets.addSighting(of: track, at: .feet(39_000), seenTypes: [])
        #expect(!first.isEmpty)
        #expect(first.allSatisfy { $0.solution == "UAE1" })
        #expect(try await targets.addSighting(of: track, at: .feet(39_000), seenTypes: []).isEmpty)
        #expect(targets.targets.value.filter { $0.solution != nil }.count == first.count)
    }

    @Test("are open again only when none of the aircraft that the user has seen fits any more")
    func areOpenAgain() async throws {
        let targets = makeTargets()
        await targets.record(scene(["B738"]), seenTypes: [])
        func track(_ callsign: ShortCode) -> Track {
            Track(.test { ($0.type, $0.callsign, $0.altitude) = ("A388", callsign, .feet(39_000)) })
        }
        let first = try await targets.addSighting(of: track("UAE1"), at: .feet(39_000), seenTypes: [])
        let second = try await targets.addSighting(of: track("UAE2"), at: .feet(39_000), seenTypes: [])
        #expect(!first.isEmpty)
        #expect(second.isEmpty)
        let points = targets.points.value

        try await targets.removeSolutions(except: ["UAE2"])
        #expect(targets.targets.value.compactMap(\.solution) == first.map { _ in "UAE2" })
        #expect(targets.points.value == points)
        try await targets.removeSolutions(except: [])
        #expect(targets.targets.value.allSatisfy { $0.solution == nil })
        #expect(targets.points.value.values.allSatisfy { $0 == 0 })
        // Now it counts again.
        #expect(try await targets.addSighting(of: track("UAE1"), at: .feet(39_000), seenTypes: []) == first)
    }

    @Test("keep the points of another device if the user has not seen the aircraft here after all")
    func keepPointsOfOtherDevice() async throws {
        let targets = makeTargets()
        await targets.record(scene(["B738"]), seenTypes: [])
        let today = LocalDay(clock.date, in: .losAngeles)
        try await targets.merge([today: Set(DailyTarget.Difficulty.allCases)])
        let track = Track(.test { ($0.type, $0.callsign, $0.altitude) = ("A388", "UAE1", .feet(39_000)) })
        #expect(try await targets.addSighting(of: track, at: .feet(39_000), seenTypes: []).isEmpty)
        #expect(targets.targets.value.contains { $0.solution != nil })
        try await targets.removeSolutions(except: [])
        #expect(targets.targets.value.allSatisfy { $0.solution == nil })
        #expect(targets.points.value == [today: 35])
    }

    @Test("are worth points that remain on the next days")
    func keepPoints() async throws {
        let targets = makeTargets()
        await targets.record(scene(["B738"]), seenTypes: [])
        let track = Track(.test { ($0.type, $0.callsign, $0.altitude) = ("A388", "UAE1", .feet(39_000)) })
        func points(of targets: [DailyTarget]) -> Int { targets.reduce(0) { $0 + $1.difficulty.points } }
        let first = points(of: try await targets.addSighting(of: track, at: .feet(39_000), seenTypes: []))
        #expect(first > 0)
        let today = LocalDay(clock.date, in: .losAngeles)
        #expect(targets.points.value == [today: first])

        clock.error += 86_400
        let next = makeTargets()
        await next.load()
        #expect(next.points.value == [today: first])
        await next.record(scene(["B738"]), seenTypes: ["B738"])
        #expect(next.points.value == [today: first])
        let second = points(of: try await next.addSighting(of: track, at: .feet(39_000), seenTypes: []))
        #expect(second > 0)
        #expect(next.points.value == [today: first, today.advanced(by: 1): second])
    }
}

@Suite("Sightings")
struct SightingTests {
    @Test("need an aircraft in view, and complete its card")
    func completeCard() throws {
        let device = try TestDevice()
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 20)
            let scene = try #require(core.scene.value)
            let time = core.environment.clock.now
            let visible = try #require(scene.flights.first { scene.isInView($0, at: time) && !$0.track.type.isEmpty })
            let hidden = try #require(scene.flights.first { !scene.isInView($0, at: time) })
            try device.simulation.run {
                let sighting = try await core.addSighting(of: visible.id)
                #expect(sighting.type == visible.track.type)
                #expect(sighting.isNewType)
                #expect(sighting.points >= 2, "A sighting is worth twice as much as the contact.")
                #expect(core.points >= sighting.points)
                let second = try await core.addSighting(of: visible.id)
                #expect(!second.isNewType)
                #expect(second.points == 0)
                #expect(second.lastMeeting == nil, "It is still the same flight.")
                await #expect(throws: AircraftNotInViewError.self) { try await core.addSighting(of: hidden.id) }
                await #expect(throws: AircraftNotInViewError.self) { try await core.addSighting(of: .test) }
            }
            let card = core.collection.contents.value?.cards[visible.track.type]
            #expect(card?.firstSighting?.address == visible.id)
            #expect(core.collection.contents.value?.seenTypes.count == 1)
            #expect(core.dailyTargets.targets.value.count == 3)
        }
        #expect(device.errors.value == [])
    }
}
