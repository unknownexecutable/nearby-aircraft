import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Spotter log")
struct SpotterLogTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private func makeLog(_ name: String = "user.sqlite", clock: any DeviceClock = SystemClock()) -> SpotterLog {
        SpotterLog(
            database: Database(path: folder.path(name), schema: [SpotterLog.schema]),
            environment: CoreEnvironment(clock: clock, timeZone: .losAngeles)
        )
    }

    private func sighting(_ type: ShortCode = "B738", altitude: Feet? = nil, speed: Knots = 200) -> SpotterLog.Sighting
    {
        SpotterLog.Sighting(name: "N1", type: type, isMilitary: false, lowestAltitude: altitude, highestSpeed: speed)
    }

    private struct ScanReference: Decodable {
        struct Aircraft: Decodable {
            let address: AircraftAddress
            let name: ShortCode
            let type: ShortCode
            let altitude: ReferenceAltitude
            let groundSpeed: Knots
            let isMilitary: Bool
            let position: LocalPoint

            var flight: Flight {
                let report = PositionReport.test(address) {
                    $0.registration = name
                    $0.type = type
                    $0.altitude = altitude.altitude
                    $0.groundSpeed = groundSpeed
                    $0.isMilitary = isMilitary
                }
                return .test(report, from: position)
            }
        }

        struct Extreme: Decodable {
            let name: String
            let value: Double
        }

        /// In seconds since 1970.
        let date: Double
        let aircraft: [Aircraft]
        let aircraftCount: Int
        let militaryCount: Int
        let lowest: Extreme?
        let fastest: Extreme?
        let types: [String: Int]
    }

    @Test("matches the reference data over several days")
    func matchesReference() async throws {
        let logs: [[ScanReference]] = try TestFiles.reference("spotter-log")
        for (index, scans) in logs.enumerated() {
            let clock = SimulatedClock(start: Date(timeIntervalSince1970: scans[0].date))
            let log = makeLog("\(index).sqlite", clock: clock)
            for (scanIndex, scan) in scans.enumerated() {
                clock.advance(by: scan.date - clock.date.timeIntervalSince1970)
                await log.record(SkyScene.test(scan.aircraft.map(\.flight)))

                let context = Comment("log \(index), scan \(scanIndex)")
                let today = log.today.value
                #expect(today.aircraftCount == scan.aircraftCount, context)
                #expect(today.militaryCount == scan.militaryCount, context)
                #expect(today.lowest?.name == scan.lowest?.name, context)
                #expect(today.lowest?.value == scan.lowest?.value, context)
                #expect(today.fastest?.name == scan.fastest?.name, context)
                #expect(today.fastest?.value == scan.fastest?.value, context)
                let types = try await log.types().map { ($0.type.string, $0.count) }
                #expect(Dictionary(uniqueKeysWithValues: types) == scan.types, context)
            }
        }
    }

    @Test("announces a new type, but not on the first day, when every type is new")
    func announcesNewTypes() async {
        let log = makeLog()
        await log.record([.test: sighting("B738")], on: "2026-12-26")
        #expect(log.today.value.newTypes.isEmpty)
        await log.record([.test: sighting("B738"), AircraftAddress(rawValue: 2): sighting("A388")], on: "2026-12-27")
        #expect(log.today.value.newTypes == ["A388"])
        #expect(log.today.value.aircraftCount == 2)
        await log.record([.test: sighting("A388")], on: "2026-12-28")
        #expect(log.today.value.newTypes.isEmpty)
    }

    @Test("knows the types of all earlier days, although it only keeps the aircraft of the last two")
    func condensesOldDays() async throws {
        let database = Database(path: folder.path("user.sqlite"), schema: [SpotterLog.schema])
        let environment = CoreEnvironment(clock: SystemClock(), timeZone: .losAngeles)
        let log = SpotterLog(database: database, environment: environment)
        let other = AircraftAddress(rawValue: 2)
        for day in ["2026-12-30", "2026-12-31", "2027-01-01"] {
            await log.record([.test: sighting("B738"), other: sighting("C172")], on: day)
        }
        await log.record([.test: sighting("B738")], on: "2027-01-02")
        let days = try await database.read { try $0.query("SELECT DISTINCT day FROM sighting") { $0.text(0) } }
        #expect(days == ["2027-01-01", "2027-01-02"])
        #expect(try await log.types() == [.init(type: "B738", count: 4), .init(type: "C172", count: 3)])

        await log.record([.test: sighting("C172"), other: sighting("A388")], on: "2027-01-09")
        #expect(log.today.value.newTypes == ["A388"])
        #expect(log.today.value.aircraftCount == 2)
    }

    @Test("adds what could not be written to the right day, even if the next one has begun")
    func survivesLockAtMidnight() async throws {
        let log = makeLog()
        let (first, second) = (AircraftAddress(rawValue: 1), AircraftAddress(rawValue: 2))
        await log.record([first: sighting("A388")], on: "2026-12-26")
        // Another process writes for longer than this one waits.
        let other = try SQLiteConnection(folder.path("user.sqlite"))
        try other.execute("BEGIN IMMEDIATE")
        await log.record([second: sighting("B744")], on: "2026-12-26")
        #expect(log.today.value.aircraftCount == 1)
        try other.execute("COMMIT")

        await log.record([first: sighting("A388")], on: "2026-12-27")
        #expect(log.today.value.aircraftCount == 1)
        #expect(try await log.types().map(\.count) == [2, 1])
    }

    @Test("counts an aircraft once, even if the app and the widget see it")
    func sharesDatabase() async throws {
        let (app, widget) = (makeLog(), makeLog())
        await app.record([.test: sighting("", altitude: 3000, speed: 200)], on: "2026-12-27")
        await widget.record([.test: sighting("B738", altitude: 2000, speed: 150)], on: "2026-12-27")
        await app.record([.test: sighting("", altitude: 2500, speed: 250)], on: "2026-12-27")
        let today = app.today.value
        #expect(today.aircraftCount == 1)
        #expect(today.lowest?.value == 2000)
        #expect(today.lowest?.type == "B738")
        #expect(today.fastest?.value == 250)
        #expect(try await app.types() == [SpotterLog.TypeCount(type: "B738", count: 1)])
    }
}
