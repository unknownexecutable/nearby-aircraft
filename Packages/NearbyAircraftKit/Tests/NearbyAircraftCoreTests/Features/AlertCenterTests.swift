import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Alerts")
struct AlertCenterTests {
    private let simulation = Simulation()
    private let folder: TemporaryFolder
    private let center: AlertCenter

    init() throws {
        folder = try TemporaryFolder()
        center = Self.makeCenter(folder, simulation)
    }

    private static func makeCenter(_ folder: TemporaryFolder, _ simulation: Simulation) -> AlertCenter {
        let database = Database(
            path: folder.path("user.sqlite"),
            schema: [SQLiteConnection.valueTable],
            executor: simulation.environment.executor
        )
        return AlertCenter(database: database, environment: simulation.environment)
    }

    private func check(_ reports: [PositionReport], revision: Int, in center: AlertCenter? = nil) throws {
        let snapshot = TrackSnapshot(of: reports, revision: revision)
        let center = center ?? self.center
        try simulation.run { await center.check(snapshot, near: .sanFrancisco) }
    }

    /// Returns a report of an aircraft that stands still in the air at a distance from the user.
    private func report(_ callsign: ShortCode, _ number: UInt32, distance: NauticalMiles) -> PositionReport {
        let position = LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: distance, y: 0))
        let time = simulation.environment.clock.now
        return .test(AircraftAddress(rawValue: number), at: position, after: time.seconds) {
            $0.callsign = callsign
            $0.groundSpeed = 0
        }
    }

    private func setRule(_ rule: AlertRule) throws { try simulation.run { [center] in try await center.setRule(rule) } }

    private var names: [String] { center.alerts.value.map(\.aircraftName) }

    @Test("need a rule with a name and at least one condition")
    func requireCompleteRule() {
        var filter = TrackFilter()
        filter.groups = [.military]
        #expect(AlertRule(name: "Close", filter: TrackFilter(), maximumDistance: 5).isComplete)
        #expect(AlertRule(name: "Military", filter: filter).isComplete)
        #expect(!AlertRule(name: "", filter: filter, maximumDistance: 5).isComplete)
        #expect(!AlertRule(name: "Everything", filter: TrackFilter()).isComplete)
    }

    @Test("report an aircraft once, when it starts to match")
    func reportsNewMatches() throws {
        let rule = AlertRule(name: "Nearby", filter: TrackFilter(), maximumDistance: 10)
        try setRule(rule)
        #expect(center.rules.value == [rule])
        try check([report("SWA1", 1, distance: 5), report("UAL2", 2, distance: 20)], revision: 1)
        #expect(names.isEmpty, "The user already sees this aircraft.")

        try check([report("SWA1", 1, distance: 4), report("UAL2", 2, distance: 9)], revision: 2)
        #expect(names == ["UAL2"])
        let alert = try #require(center.alerts.value.first)
        #expect(alert.ruleName == "Nearby")
        #expect(abs((alert.distance ?? 0) - 9) < 0.1)
        try check([report("UAL2", 2, distance: 8)], revision: 3)
        #expect(names == ["UAL2"])
    }

    @Test("do not report an aircraft that has come close right before a pause of the app")
    func ignoresOldReports() throws {
        try setRule(AlertRule(name: "Nearby", filter: TrackFilter(), maximumDistance: 10))
        try check([], revision: 1)
        let last = report("UAL2", 2, distance: 9)
        try simulation.advance(by: 390)
        try check([last], revision: 2)
        #expect(names.isEmpty)
        try check([report("UAL2", 2, distance: 9)], revision: 3)
        #expect(names == ["UAL2"])
    }

    @Test("do not report an aircraft again whenever a ground station has made up another address for it")
    func ignoreSyntheticAddresses() throws {
        try setRule(AlertRule(name: "Nearby", filter: TrackFilter(), maximumDistance: 10))
        try check([], revision: 1)
        let address = try #require(AircraftAddress("~2a1b3c"))
        try check([report("", address.rawValue, distance: 5)], revision: 2)
        #expect(names.isEmpty)
    }

    @Test("report an aircraft again only after it has been away for an hour")
    func respectsPause() throws {
        try setRule(AlertRule(name: "Nearby", filter: TrackFilter(), maximumDistance: 10))
        try check([], revision: 1)
        try check([report("UAL2", 2, distance: 9)], revision: 2)
        try simulation.advance(by: 1800)
        try check([report("UAL2", 2, distance: 9)], revision: 3)
        try simulation.advance(by: 3000)
        try check([report("UAL2", 2, distance: 9)], revision: 4)
        #expect(names == ["UAL2"], "It has never been away for an hour.")
        try simulation.advance(by: 3700)
        try check([report("UAL2", 2, distance: 9)], revision: 5)
        #expect(names == ["UAL2", "UAL2"])
    }

    @Test("do not get lost if the user adds a rule during a check", arguments: 1...30 as ClosedRange<UInt64>)
    func storesConcurrentChanges(seed: UInt64) throws {
        let simulation = Simulation(seed: seed)
        let center = Self.makeCenter(folder, simulation)
        let rules = ["First", "Second"].map { AlertRule(name: $0, filter: TrackFilter()) }
        let snapshot = TrackSnapshot(of: [report("SWA1", 1, distance: 5)], revision: 2)
        try simulation.run {
            try await center.setRule(rules[0])
            await center.check(TrackSnapshot(of: [], revision: 1), near: nil)
            async let check: Void = center.check(snapshot, near: nil)
            try await center.setRule(rules[1])
            await check
        }
        let restarted = Self.makeCenter(folder, simulation)
        _ = try simulation.run { await restarted.load() }
        #expect(restarted.rules.value == rules)
        #expect(restarted.alerts.value.count == 1)
    }

    @Test("never report what the user already sees, whenever a rule is added", arguments: 1...30 as ClosedRange<UInt64>)
    func comparesAllAircraftWithNewRule(seed: UInt64) throws {
        let simulation = Simulation(seed: seed)
        let center = Self.makeCenter(folder, simulation)
        let tracks = TrackStore()
        try simulation.run {
            try await center.setRule(AlertRule(name: "First", filter: TrackFilter()))
            await center.check(tracks.snapshot, near: nil)
            async let checks: Void = {
                // There is always one more aircraft, and the first rule reports it.
                for number in 1...12 as ClosedRange<UInt32> {
                    let time = simulation.environment.clock.now
                    let report = PositionReport.test(AircraftAddress(rawValue: number), after: time.seconds)
                    await tracks.ingest(TrafficScan(provider: .adsbLol, timestamp: time, reports: [report]))
                    await center.check(tracks.snapshot, near: nil)
                }
            }()
            for _ in 0..<8 { try await center.setRule(AlertRule(name: "Later", filter: TrackFilter())) }
            await checks
        }
        #expect(!center.alerts.value.contains { $0.ruleName == "Later" && $0.address.rawValue == 1 })
    }

    @Test("survive a restart without repeating an alert")
    func survivesRestart() throws {
        let rule = AlertRule(name: "All", filter: TrackFilter())
        try setRule(rule)
        try check([report("SWA1", 1, distance: 5)], revision: 1)
        try check([report("UAL2", 2, distance: 5)], revision: 2)
        try simulation.run { [center] in await center.finish() }

        let next = Self.makeCenter(folder, simulation)
        try check([report("SWA1", 1, distance: 5), report("UAL2", 2, distance: 5)], revision: 1, in: next)
        #expect(next.rules.value == [rule])
        #expect(next.alerts.value.map(\.aircraftName) == ["UAL2"])

        try simulation.run { try await next.removeRule(rule.id) }
        #expect(next.rules.value.isEmpty)
        #expect(next.alerts.value.isEmpty)
    }

    @Test("report the first match of a rule, even if the app was started again after the rule was added")
    func remembersCheckedRules() throws {
        try setRule(AlertRule(name: "Nearby", filter: TrackFilter(), maximumDistance: 10))
        try check([], revision: 1)
        let next = Self.makeCenter(folder, simulation)
        try check([report("UAL2", 2, distance: 9)], revision: 1, in: next)
        #expect(next.alerts.value.map(\.aircraftName) == ["UAL2"])
    }

    @Test("follow a rule that has been changed")
    func changesRule() throws {
        var rule = AlertRule(name: "Nearby", filter: TrackFilter(), maximumDistance: 10)
        try setRule(rule)
        try check([], revision: 1)
        rule.name = "Far away"
        rule.maximumDistance = 100
        try setRule(rule)
        #expect(center.rules.value == [rule])
        try check([report("SWA1", 1, distance: 50)], revision: 2)
        #expect(names.isEmpty, "The user already sees this aircraft.")
        try check([report("UAL2", 2, distance: 50)], revision: 3)
        #expect(center.alerts.value.map(\.ruleName) == ["Far away"])
    }

    @Test("end with the oldest ones when there are more than 100")
    func limitsHistory() throws {
        try setRule(AlertRule(name: "All", filter: TrackFilter()))
        try check([], revision: 1)
        for hour in 1...10 {
            try check(
                (1...12).map { report(ShortCode("SWA\(hour)"), UInt32(hour * 100 + $0), distance: 5) },
                revision: hour + 1
            )
            try simulation.advance(by: 3700)
        }
        #expect(names.count == 100)
        #expect(names.first == "SWA10")
        #expect(names.last == "SWA2")
    }

    @Test("can be removed from the list, and do not come back")
    func removesAlerts() throws {
        try setRule(AlertRule(name: "All", filter: TrackFilter()))
        try check([], revision: 1)
        try check([report("UAL2", 2, distance: 5)], revision: 2)
        #expect(names == ["UAL2"])
        try simulation.run { [center] in try await center.removeAlerts() }
        try check([report("UAL2", 2, distance: 4)], revision: 3)
        #expect(names.isEmpty)
        #expect(center.rules.value.count == 1)
    }

    @Test("remain as they are if a change cannot be stored")
    func survivesFullDisk() throws {
        let database = Database(
            path: folder.path("small.sqlite"),
            schema: [SQLiteConnection.valueTable],
            executor: simulation.environment.executor
        )
        let center = AlertCenter(database: database, environment: simulation.environment)
        let rule = AlertRule(name: "All", filter: TrackFilter())
        try simulation.run {
            await database.resume()
            try await center.setRule(rule)
            _ = try await database.read { try $0.query("PRAGMA max_page_count = 5") { $0.integer(0) } }
            let largeRule = AlertRule(name: String(repeating: "x", count: 100_000), filter: TrackFilter())
            await #expect(throws: DatabaseError.self) { try await center.setRule(largeRule) }
        }
        #expect(center.rules.value == [rule])
    }

    @Test("ignore aircraft on the ground until they have taken off")
    func ignoresGroundTraffic() throws {
        try setRule(AlertRule(name: "Nearby", filter: TrackFilter(), maximumDistance: 10))
        try check([], revision: 1)
        var aircraft = report("SWA1", 1, distance: 2)
        aircraft.altitude = .ground
        try check([aircraft], revision: 2)
        #expect(names.isEmpty)
        aircraft.altitude = .feet(500)
        try check([aircraft], revision: 3)
        #expect(names == ["SWA1"])
    }

    @Test("are limited to 12 per rule and hour, and prefer the closest aircraft")
    func limitsAlerts() throws {
        try setRule(AlertRule(name: "All", filter: TrackFilter()))
        try check([], revision: 1)
        try check((1...30).map { report(ShortCode("SWA\($0)"), $0, distance: Double(40 - $0)) }, revision: 2)
        #expect(names == (19...30).reversed().map { "SWA\($0)" })
        try check((31...40).map { report("SWA1", $0, distance: 1) }, revision: 3)
        #expect(names.count == 12)
    }

    @Test("with a distance need the location of the user")
    func requiresLocation() throws {
        try setRule(AlertRule(name: "Nearby", filter: TrackFilter(), maximumDistance: 10))
        try simulation.run { [center] in
            await center.check(TrackSnapshot(of: []), near: nil)
            await center.check(TrackSnapshot(of: [report("SWA1", 1, distance: 5)]), near: nil)
        }
        #expect(names.isEmpty)
    }
}
