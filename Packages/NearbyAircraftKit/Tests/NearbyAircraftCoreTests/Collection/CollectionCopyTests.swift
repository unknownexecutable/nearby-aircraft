import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Copy of the collection")
struct CollectionCopyTests {
    private let first: TestDevice
    private let second: TestDevice
    private let today: LocalDay

    init() throws {
        (first, second) = (try TestDevice(), try TestDevice())
        today = LocalDay(first.simulation.clock.date, in: .losAngeles)
    }

    private struct Sight: Sendable {
        let type: ShortCode
        let address: UInt32
        let daysAgo: Double
    }

    private static func contact(_ sight: Sight, before date: Date) -> AircraftCard.Contact {
        AircraftCard.Contact(
            date: date - sight.daysAgo * 86_400,
            address: AircraftAddress(rawValue: sight.address),
            name: "UAL\(sight.address % 1000)",
            registration: "N12345",
            distance: 3.21,
            altitude: .feet(12_000)
        )
    }

    /// Returns a core with a collection.
    private func core(of device: TestDevice, seeing sights: [Sight]) throws -> AircraftCore {
        let core = device.makeCore()
        let date = device.simulation.clock.date
        try device.simulation.run {
            for sight in sights {
                let report = PositionReport.test(AircraftAddress(rawValue: sight.address)) { report in
                    (report.type, report.callsign) = (sight.type, ShortCode("UAL\(sight.address % 1000)"))
                }
                _ = try await core.addSighting(of: Track(report), Self.contact(sight, before: date))
            }
        }
        return core
    }

    /// Takes the copy the same way as the app.
    private func send(from source: (TestDevice, AircraftCore), to target: (TestDevice, AircraftCore)) throws {
        let data = try JSONEncoder().encode(
            try source.0.simulation.run { [core = source.1] in try await core.collectionCopy() }
        )
        let copy = try JSONDecoder().decode(CollectionCopy.self, from: data)
        try target.0.simulation.run { [core = target.1] in try await core.merge(copy) }
    }

    @Test("contains everything that the points and the streak are made of")
    func isComplete() throws {
        let sights = [
            Sight(type: "B738", address: 0xA00001, daysAgo: 3), Sight(type: "A388", address: 0x76CDB0, daysAgo: 2),
            Sight(type: "B738", address: 0xA00002, daysAgo: 1),
        ]
        let (old, new) = (try core(of: first, seeing: sights), try core(of: second, seeing: []))
        try first.simulation.run { [today] in
            try await old.dailyTargets.merge([today.advanced(by: -1): [.easy, .hard]])
            try await old.handoffs.merge([today: 2])
        }
        try send(from: (first, old), to: (second, new))
        let (expected, contents) = (
            try #require(old.collection.contents.value), try #require(new.collection.contents.value)
        )
        #expect(contents == expected)
        #expect(contents.points == expected.points && contents.points > 0)
        #expect(contents.streak(on: second.simulation.clock.date, in: .losAngeles) == 3)
        #expect(new.dailyTargets.points.value == [today.advanced(by: -1): 25])
        #expect(new.handoffs.contents.value.points == [today: 2 * Handoff.points])
        #expect(second.errors.value == [])
    }

    @Test("counts the earlier one of two contacts, no matter which device gets to know it first")
    func keepsEarlierContacts() throws {
        let early = Sight(type: "B738", address: 0xA00001, daysAgo: 5)
        let late = Sight(type: "B738", address: 0xA00002, daysAgo: 2)
        let cores = (
            try core(of: first, seeing: [early, Sight(type: "C172", address: 0xA00003, daysAgo: 1)]),
            try core(of: second, seeing: [late, Sight(type: "A388", address: 0x76CDB0, daysAgo: 3)])
        )
        try send(from: (first, cores.0), to: (second, cores.1))
        try send(from: (second, cores.1), to: (first, cores.0))
        let contents = try #require(cores.0.collection.contents.value)
        #expect(contents == cores.1.collection.contents.value)
        #expect(contents.seenTypes == ["B738", "C172", "A388"])
        #expect(contents.cards["B738"]?.firstContact.address.rawValue == early.address)
        #expect(contents.cards["B738"]?.firstSighting?.address.rawValue == early.address)
        #expect(contents.sightingDays.count == 4)

        // What a device already knows changes nothing.
        let revision = cores.0.collection.contents.revision.number
        try send(from: (second, cores.1), to: (first, cores.0))
        #expect(cores.0.collection.contents.revision.number == revision)
    }

    @Test("forgets the day of a sighting from another device, too, if the user has not seen the aircraft after all")
    func forgetsSightings() throws {
        let sight = Sight(type: "B738", address: 0xA00001, daysAgo: 1)
        let (old, new) = (try core(of: first, seeing: [sight]), try core(of: second, seeing: []))
        try send(from: (first, old), to: (second, new))
        #expect(new.collection.contents.value?.sightingDays == [today.advanced(by: -1)])
        try second.simulation.run { try await new.removeSightings(of: "B738") }
        #expect(new.collection.contents.value?.seenTypes == [])
        #expect(new.collection.contents.value?.sightingDays == [])
    }

    @Test("does not show the targets of an earlier day again")
    func ignoresOldTargets() throws {
        let sky = SimulatedSky(count: 60, around: .sanFrancisco, radius: 20, seed: 3)
        let device = try TestDevice(sky: sky)
        let core = device.makeCore()
        try device.run(core) { try device.advance(by: 30) }
        #expect(core.dailyTargets.targets.value.count == 3)
        try device.advance(by: 86_400)
        let nextCore = device.makeCore()
        try device.simulation.run { [today] in try await nextCore.dailyTargets.merge([today: [.medium]]) }
        #expect(nextCore.dailyTargets.points.value == [today: 10])
        #expect(nextCore.dailyTargets.targets.value == [])
    }

    @Test("gives the points for a target only once, even if the user has installed the app again on the same day")
    func countsTargetsOnce() throws {
        let device = try TestDevice(sky: SimulatedSky(count: 60, around: .sanFrancisco, radius: 20, seed: 3))
        let core = device.makeCore()
        try device.run(core) { try device.advance(by: 30) }
        let target = try #require(core.dailyTargets.targets.value.first { $0.difficulty == .easy })
        let scene = try #require(core.scene.value)
        let flight = try #require(
            scene.flights.first { target.goal.isReached(by: $0.track, at: $0.track.altitude, seenTypes: []) }
        )
        let contact = Self.contact(
            Sight(type: "B738", address: 0xA00001, daysAgo: 0),
            before: device.simulation.clock.date
        )
        try device.simulation.run { [today] in
            try await core.dailyTargets.merge([today: [.easy]])
            let sighting = try await core.addSighting(of: flight.track, contact)
            #expect(!sighting.targets.contains { $0.difficulty == .easy })
        }
        #expect(core.dailyTargets.targets.value.first { $0.difficulty == .easy }?.solution != nil)
    }

    @Test("keeps what arrives from another device while the targets of the day are chosen", arguments: 1...20)
    func joinsWhileChoosing(seed: UInt64) throws {
        let device = try TestDevice(seed: seed)
        let core = device.makeCore()
        let scene = SkyScene.test([
            .test(.test(.test) { $0.type = "B738" }, from: LocalPoint(x: 1, y: 1))
        ])
        let yesterday = today.advanced(by: -1)
        try device.simulation.run {
            async let choice: Void = core.dailyTargets.record(scene, seenTypes: [])
            async let copy: Void = core.dailyTargets.merge([yesterday: [.hard]])
            _ = try await (choice, copy)
        }
        #expect(core.dailyTargets.targets.value.count == 3)
        #expect(core.dailyTargets.points.value[yesterday] == 20)
    }

    /// A later version that cannot read this would lose the collections of everybody who has deleted the app.
    @Test("can be read in the format of the first version of the app")
    func readsFirstFormat() throws {
        let text = """
            {"airlines":["UAL",820000000],"countries":["US",820000000],\
            "firstContacts":["B738",[820000000,"a00001","UAL1","N12345",3.5,12000]],\
            "firstSightings":["B738",[820000000,"a00001","UAL1","N12345",3.5,null]],\
            "handoffCounts":[{"number":20815},2],"sightingDays":[{"number":20815}],\
            "targets":[{"number":20815},[0,2]]}
            """
        let (date, day) = (Date(timeIntervalSinceReferenceDate: 820_000_000), LocalDay(number: 20_815))
        func contact(at altitude: Altitude) -> AircraftCard.Contact {
            AircraftCard.Contact(
                date: date,
                address: AircraftAddress(rawValue: 0xA00001),
                name: "UAL1",
                registration: "N12345",
                distance: 3.5,
                altitude: altitude
            )
        }
        let copy = CollectionCopy(
            firstContacts: ["B738": contact(at: .feet(12_000))],
            firstSightings: ["B738": contact(at: .unknown)],
            airlines: ["UAL": date],
            countries: ["US": date],
            sightingDays: [day],
            targets: [day: [.easy, .hard]],
            handoffCounts: [day: 2]
        )
        #expect(try JSONDecoder().decode(CollectionCopy.self, from: Data(text.utf8)) == copy)
    }

    @Test("keeps the day of a sighting as it was where the user was")
    func keepsDays() throws {
        let core = try core(of: first, seeing: [])
        // In the evening in Los Angeles, it is already the next day in London.
        let date = today.noon(in: .losAngeles) + 10 * 3600
        let contact = Self.contact(Sight(type: "B738", address: 0xA00001, daysAgo: 0), before: date)
        let copy = CollectionCopy(
            firstContacts: ["B738": contact],
            firstSightings: ["B738": contact],
            airlines: [:],
            countries: [:],
            sightingDays: [today.advanced(by: 1)],
            targets: [:],
            handoffCounts: [:]
        )
        try first.simulation.run { try await core.merge(copy) }
        #expect(core.collection.contents.value?.sightingDays == copy.sightingDays)
    }

    @Test("fits into the megabyte that iCloud accepts, even with every type of the world after ten years")
    func isSmall() throws {
        let date = first.simulation.clock.date + 0.123_456
        let contact = Self.contact(Sight(type: "B738", address: 0xABCDEF, daysAgo: 1), before: date)
        let contacts = Atlas.bundled.aircraftTypes.mapValues { _ in contact }
        #expect(contacts.count > 2000)
        let codes = (0..<1000).map { ShortCode("A\($0)") }
        let days = (0..<3650).map(today.advanced(by:))
        let copy = CollectionCopy(
            firstContacts: contacts,
            firstSightings: contacts,
            airlines: Dictionary(uniqueKeysWithValues: codes.map { ($0, date) }),
            countries: Dictionary(uniqueKeysWithValues: codes.prefix(250).map { ($0, date) }),
            sightingDays: Set(days),
            targets: Dictionary(uniqueKeysWithValues: days.map { ($0, Set(DailyTarget.Difficulty.allCases)) }),
            handoffCounts: Dictionary(uniqueKeysWithValues: days.map { ($0, 1) })
        )
        #expect(try JSONEncoder().encode(copy).count < 800_000)
    }
}
