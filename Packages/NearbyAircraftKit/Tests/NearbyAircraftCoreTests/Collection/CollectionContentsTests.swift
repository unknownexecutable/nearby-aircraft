import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Collection contents")
struct CollectionContentsTests {
    private func card(_ type: ShortCode, isSeen: Bool = false) -> AircraftCard {
        let contact = AircraftCard.Contact(
            date: Date(timeIntervalSince1970: 0),
            address: .test,
            name: "N1",
            registration: "N1",
            distance: 1,
            altitude: .feet(1000)
        )
        let scarcity = Atlas.bundled.aircraftType(type)?.scarcity ?? .common
        return AircraftCard(
            type: type,
            scarcity: scarcity,
            firstContact: contact,
            firstSighting: isSeen ? contact : nil
        )
    }

    @Test("are worth more the rarer a type is, and three times as much if the user has seen it")
    func countPoints() {
        var contents = CollectionContents()
        #expect(contents.points == 0)
        // On an average day, 3,500 of the first are in the air, 160 of the second, 8 of the third and one of the last.
        for (type, points) in [("B738", 1), ("B744", 3), ("DC3", 10), ("B52", 30)] as [(ShortCode, Int)] {
            contents.cards = [type: card(type)]
            #expect(contents.points == points)
            #expect(contents.sightingPoints(since: .distantPast) == 0)
            contents.cards = [type: card(type, isSeen: true)]
            #expect(contents.points == 3 * points)
            #expect(contents.sightingPoints(since: .distantPast) == 2 * points)
            #expect(contents.sightingPoints(since: Date(timeIntervalSince1970: 1)) == 0)
        }
        contents.cards = [:]
        contents.airlines = ["UAL": Date()]
        contents.countries = ["US": Date(), "CA": Date()]
        #expect(contents.points == 5)
    }

    @Test(
        "have a streak of days, of which one a week may be missing",
        arguments: [
            // The days before today, with today first.
            ("", 0), ("x", 1), (".x", 1), ("..x", 1), ("...x", 0), ("xxx", 3), (".xxx", 3), ("..xxx", 3), ("x.xx", 3),
            ("x..xx", 1), ("x.x.xx", 2), ("x.xxxxxx.xx", 9), ("x.xxxxx.xx", 6), (".xxxxxx.x", 7), ("..xxxxxx.x", 7),
            ("..xxxxx.x", 5),
        ]
    )
    func haveStreak(days: String, length: Int) {
        let now = Date(timeIntervalSince1970: 1_798_315_200)
        let today = LocalDay(now, in: .gmt)
        var contents = CollectionContents()
        contents.sightingDays = Set(
            days.enumerated().filter { $0.element == "x" }.map { today.advanced(by: -$0.offset) }
        )
        #expect(contents.streak(on: now, in: .gmt) == length)
    }

    @Test("know the day at the place of the user")
    func useLocalDay() throws {
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // December 27, 2026, 00:30 in London, and 16:30 on the day before in Los Angeles.
        let date = try Date("2026-12-27T00:30:00Z", strategy: .iso8601)
        #expect(LocalDay(date, in: .gmt).distance(to: LocalDay(date, in: losAngeles)) == -1)
        #expect(LocalDay(Date(timeIntervalSince1970: -1), in: .gmt).number == -1)
    }
}

@Suite("Aircraft types")
struct AircraftTypeTests {
    @Test("have a name and a number from the real traffic")
    func haveNames() throws {
        let type = try #require(Atlas.bundled.aircraftType("B744"))
        #expect(type.name == "Boeing 747-400")
        #expect(type.engineCount == 4)
        #expect(type.scarcity == .uncommon)
        #expect((100...300).contains(type.dailyCount))
        #expect(Atlas.bundled.aircraftType("C172")?.scarcity == .common)
        #expect(Atlas.bundled.aircraftType("U2")?.scarcity == .veryRare)
        #expect(Atlas.bundled.aircraftType("XXXX") == nil)
        #expect(Atlas.bundled.aircraftTypes.values.allSatisfy { !$0.name.isEmpty })
    }

    @Test("of every set are received in the real traffic", arguments: CollectionSet.allCases)
    func areAttainable(set: CollectionSet) {
        #expect(set.types.count >= 7)
        #expect(Set(set.types).count == set.types.count)
        for code in set.types { #expect(Atlas.bundled.aircraftType(code)?.dailyCount ?? 0 > 0, "\(code)") }
    }

    @Test("of the sets of a manufacturer are its own", arguments: [CollectionSet.airbus, .boeing, .embraer])
    func belongToManufacturer(set: CollectionSet) {
        for code in set.types {
            #expect(Atlas.bundled.aircraftType(code)?.name.lowercased().hasPrefix(set.rawValue) == true, "\(code)")
        }
    }
}
