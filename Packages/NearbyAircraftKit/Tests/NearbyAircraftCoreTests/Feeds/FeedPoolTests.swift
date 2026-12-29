import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Feed pool")
struct FeedPoolTests {
    private static let location = Coordinate(clampingLatitude: 37.774929, longitude: -122.419416)
    private static let query = FeedQuery.around(CoarseCoordinate(location), radius: 60)
    private static let providers: [SimulatedNetwork.Server] = [.adsbLol, .adsbFi]

    private let simulation = Simulation()
    private let network: SimulatedNetwork
    private let folder: TemporaryFolder
    private let pool: FeedPool

    init() throws {
        let sky = SimulatedSky(count: 40, around: Self.location, radius: 70, seed: 3)
        network = SimulatedNetwork(simulation.clock, sky: sky)
        folder = try TemporaryFolder()
        let environment = simulation.environment
        pool = FeedPool(RequestGateway(network, in: folder, environment), environment: environment)
    }

    private func scan(_ query: FeedQuery = query, _ priority: RequestPriority = .immediate) throws -> TrafficScan {
        try simulation.run { [pool] in try await pool.scan(query, priority: priority) }
    }

    // MARK: Servers

    @Test("takes turns, because the feeds have different receivers")
    func takesTurns() throws {
        let scans = try (0..<4).map { _ in try scan() }
        #expect(scans.map(\.provider) == [.adsbLol, .adsbFi, .adsbLol, .adsbFi])
        #expect(scans.allSatisfy { $0.reports.count > 10 && $0.coverage?.radius == 60 })
        #expect(network.violations.isEmpty)
    }

    @Test(
        "finds aircraft while one server has any problem and the other one works",
        arguments: SimulatedNetwork.Behavior.allCases,
        providers
    )
    func toleratesFailure(behavior: SimulatedNetwork.Behavior, server: SimulatedNetwork.Server) throws {
        network[server] = behavior
        let clock = simulation.environment.clock
        for _ in 0..<10 {
            let start = clock.now
            let scan = try scan()
            #expect(!scan.reports.isEmpty)
            #expect(clock.now - start < 8)
            #expect(clock.now - scan.timestamp < 30, "An outdated list does not count as an answer.")
            try simulation.advance(by: 60)
        }
        #expect(network.violations.isEmpty)
    }

    @Test("asks the other server if the first one takes too long")
    func hedges() throws {
        network[.adsbLol] = .unresponsive
        let start = simulation.clock.uptime
        #expect(try scan().provider == .adsbFi)
        #expect((2.5...3.2).contains(simulation.clock.uptime - start))
    }

    @Test("does not wait again and again for a server that does not respond")
    func remembersUnresponsiveServer() throws {
        network[.adsbLol] = .unresponsive
        var durations: [Seconds] = []
        for _ in 0..<6 {
            let start = simulation.clock.uptime
            #expect(try scan(Self.query, .routine).provider == .adsbFi)
            durations.append(simulation.clock.uptime - start)
            try simulation.advance(by: 9)
        }
        #expect(durations.prefix(2).allSatisfy { $0 > 2.5 })
        #expect(durations.dropFirst(2).allSatisfy { $0 < 1 })
    }

    @Test("finds an aircraft that only one of the servers knows, and saves the quota if both do")
    func findsAircraft() throws {
        let address = network.sky.aircraft[0].address
        func find() throws -> TrafficScan {
            try simulation.run { [pool] in try await pool.find(.address(address), priority: .immediate) }
        }
        #expect(try find().provider == .adsbFi)
        #expect(network.requests(to: .adsbLol).isEmpty)
        network[.adsbFi] = .emptyLists
        let scan = try find()
        #expect(scan.provider == .adsbLol)
        #expect(scan.reports.map(\.address) == [address])
    }

    @Test("finds all aircraft with one of several callsigns, with a single request if possible")
    func findsSeveralAircraft() throws {
        let aircraft = network.sky.aircraft.prefix(3)
        let query = FeedQuery.callsigns(aircraft.map(\.callsign) + ["SWA9999"])
        func find() throws -> [AircraftAddress] {
            try simulation.run { [pool] in try await pool.find(query, priority: .immediate).reports.map(\.address) }
        }
        #expect(try Set(find()) == Set(aircraft.map(\.address)))
        #expect(network.requests.map(\.server) == [.adsbLol])
        network[.adsbLol] = .unreachable
        #expect(try Set(find()) == Set(aircraft.map(\.address)))
        #expect(network.requests(to: .adsbFi).count == 4)
        #expect(network.violations.isEmpty)
    }

    @Test("returns what it has found if the server fails before the last of several requests")
    func returnsPartOfResult() throws {
        network[.adsbLol] = .unreachable
        let aircraft = network.sky.aircraft.prefix(3)
        let environment = simulation.environment
        let scan = try simulation.run { [pool, network] in
            let failure = environment.startTask {
                while network.requests(to: .adsbFi).isEmpty { try? await environment.clock.sleep(for: 0.1) }
                // The second request follows a second after the first one.
                try? await environment.clock.sleep(for: 0.7)
                network[.adsbFi] = .unreachable
            }
            defer { failure.cancel() }
            return try await pool.find(.callsigns(aircraft.map(\.callsign)), priority: .immediate)
        }
        #expect(scan.reports.map(\.address) == aircraft.prefix(1).map(\.address))
        #expect(network.requests(to: .adsbFi).count == 2)
    }

    @Test(
        "fails in time if no server works",
        arguments: [SimulatedNetwork.Behavior.unresponsive, .unreachable, .forbidden, .unexpectedJSON]
    )
    func failsWithoutServers(behavior: SimulatedNetwork.Behavior) throws {
        for server in Self.providers { network[server] = behavior }
        let start = simulation.clock.uptime
        #expect(throws: FeedError.self) { try scan() }
        #expect(simulation.clock.uptime - start < 8)
    }

    @Test("ends immediately when its task is cancelled")
    func respectsCancellation() throws {
        for server in Self.providers { network[server] = .unresponsive }
        let environment = simulation.environment
        let duration = try simulation.run { [pool] in
            let start = environment.clock.now
            let task = environment.startTask {
                await #expect(throws: CancellationError.self) { try await pool.scan(Self.query, priority: .immediate) }
            }
            try await environment.clock.sleep(for: 1)
            task.cancel()
            await task.value
            return environment.clock.now - start
        }
        #expect(duration < 1.1)
    }

    @Test("knows which provider can answer a query")
    func choosesProvider() throws {
        let aircraft = network.sky.aircraft[0]
        #expect(try scan(.military).provider == .adsbFi)
        #expect(try scan(.callsigns([aircraft.callsign])).reports.map(\.address) == [aircraft.address])
        #expect(try scan(.registrations([aircraft.registration])).reports.contains { $0.address == aircraft.address })
        #expect(try scan(.callsigns(["SWA1", "SWA2"])).provider == .adsbLol)
        #expect(try scan(.callsigns(["SWA1", "SWA2"])).provider == .adsbLol)
        #expect(try scan(.squawk(aircraft.squawk)).reports.contains { $0.address == aircraft.address })
        let details = try scan(.address(aircraft.address))
        #expect(details.reports.count == 1)
        #expect(details.instruments?.mach == 0.744)
        #expect(network.violations.isEmpty)
    }

    // MARK: Quota

    @Test("keeps the daily quota even if the user refreshes every 30 seconds for a day")
    func keepsQuota() throws {
        network.sky = SimulatedSky(aircraft: [])
        for _ in 0..<(86_400 / 30) {
            _ = try scan()
            try simulation.advance(by: 29)
        }
        let requests = Dictionary(grouping: network.requests(to: .adsbLol)) { Int($0.timeIntervalSince1970 / 86_400) }
        #expect(requests.values.allSatisfy { $0.count <= SimulatedNetwork.dailyQuota })
        #expect(network.violations.isEmpty)
    }

    @Test("stops asking a server whose quota others have used up")
    func respectsOtherClients() throws {
        network.otherClientsRequestCount = SimulatedNetwork.dailyQuota
        for _ in 0..<20 { #expect(try scan().provider == .adsbFi) }
        #expect(network.requests(to: .adsbLol).count == 1)
    }

    // MARK: Time

    @Test(
        "knows the age of each position, however wrong the clock of the device is",
        arguments: [0, 0.4, 3, 5, -2, -40, 90, -90, 10_800, -93_600] as [Seconds]
    )
    func measuresAge(error: Seconds) throws {
        simulation.clock.error = error
        for _ in 0..<4 {
            let scan = try scan()
            let age = simulation.environment.clock.now - scan.timestamp
            #expect((0..<1.8).contains(age))
            #expect(scan.reports.allSatisfy { abs(scan.timestamp - $0.timestamp - 0.4) < 1e-6 })
            try simulation.advance(by: 20)
        }
    }
}
