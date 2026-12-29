import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// The user is in San Francisco. There is traffic all over the United States.
@Suite("Area poller")
struct AreaPollerTests {
    static let kansas = Coordinate(clampingLatitude: 38, longitude: -98)
    let denver = Coordinate(clampingLatitude: 39.8, longitude: -104.7)
    let surroundings = CoverageArea(center: CoarseCoordinate(.sanFrancisco).coordinate, radius: 25)

    let simulation = Simulation()
    let network: SimulatedNetwork
    private let folder: TemporaryFolder
    let tracks = TrackStore()
    let gateway: RequestGateway
    let poller: AreaPoller

    init() throws {
        let sky = SimulatedSky(count: 1000, around: Self.kansas, radius: 1300, seed: 9)
        network = SimulatedNetwork(simulation.clock, sky: sky)
        folder = try TemporaryFolder()
        let environment = simulation.environment
        gateway = RequestGateway(network, in: folder, environment)
        poller = AreaPoller(
            feeds: FeedPool(gateway, environment: environment),
            tracks: tracks,
            environment: environment
        )
    }

    /// Runs the poller while `body` lets time pass.
    func whilePolling(_ body: () throws -> Void) throws {
        let task = simulation.environment.startTask { [poller] in await poller.run() }
        try body()
        task.cancel()
        try simulation.run { await task.value }
        #expect(network.violations.isEmpty)
    }

    var requestCount: Int { network.requests.count }

    func setServers(_ behavior: SimulatedNetwork.Behavior) {
        (network[.adsbLol], network[.adsbFi]) = (behavior, behavior)
    }

    func viewport(around center: Coordinate, radius: NauticalMiles) -> MapViewport {
        MapViewport(around: center, radius: radius, size: CGSize(width: 400, height: 800))
    }

    var countryViewport: MapViewport {
        MapViewport(center: Self.kansas, pointsPerDegree: 12, size: CGSize(width: 400, height: 500))
    }

    @Test("updates the surroundings of the user every five seconds")
    func updatesSurroundings() throws {
        try whilePolling {
            try simulation.advance(by: 10)
            #expect(requestCount == 0, "The location is unknown.")
            #expect(poller.surroundingsCoverage.value == .loading)

            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 3)
            #expect(poller.surroundingsCoverage.value == .complete)
            try simulation.advance(by: 60)
            #expect((10...13).contains(requestCount))
        }
    }

    @Test("asks the servers in turn until the share of the day of one of them has been used", arguments: [true, false])
    func usesBothServers(showsMap: Bool) throws {
        try whilePolling {
            let map = showsMap ? viewport(around: .sanFrancisco, radius: 40) : nil
            poller.request.update { ($0.surroundings, $0.viewport) = (surroundings, map) }
            try simulation.advance(by: 120)
            let counts = [SimulatedNetwork.Server.adsbLol, .adsbFi].map { network.requests(to: $0).count }
            #expect(counts[0] > 8)
            #expect(abs(counts[0] - counts[1]) < 3)

            network.otherClientsRequestCount = SimulatedNetwork.dailyQuota * 9 / 10
            try simulation.advance(by: 120)
            #expect(network.requests(to: .adsbFi).count > counts[1] * 5 / 2)
            #expect(poller.surroundingsCoverage.value == .complete)
        }
    }

    /// Replaces some of the aircraft by 40 that stay up to 70 miles from the user. Returns their addresses.
    private func addHoveringAircraft() -> [AircraftAddress] {
        var aircraft = SimulatedSky(count: 40, around: .sanFrancisco, radius: 70, seed: 3).aircraft
        for index in aircraft.indices { aircraft[index].groundSpeed = 0 }
        network.sky.aircraft.replaceSubrange(aircraft.indices, with: aircraft)
        return aircraft.map(\.address)
    }

    @Test(
        "finds all aircraft although each server receives only some of them, and keeps them",
        arguments: [DataUsage.unrestricted, .minimal],
        [true, false]
    )
    func combinesServers(dataUsage: DataUsage, showsMap: Bool) throws {
        let addresses = addHoveringAircraft()
        network.unreceivedAircraft = [.adsbLol: Set(addresses.prefix(10)), .adsbFi: Set(addresses.suffix(10))]
        try whilePolling {
            let map = showsMap ? viewport(around: .sanFrancisco, radius: 300) : nil
            poller.request.update {
                ($0.surroundings, $0.viewport, $0.dataUsage) = (showsMap ? nil : surroundings, map, dataUsage)
            }
            try simulation.advance(by: 250)
            for _ in 0..<100 {
                try simulation.advance(by: 10)
                #expect(addresses.count { tracks.snapshot.tracks[$0] != nil } == 40)
            }
        }
    }

    @Test(
        "does not rely on a server that has lost its receivers",
        arguments: [SimulatedNetwork.Server.adsbLol, .adsbFi],
        [true, false]
    )
    func toleratesEmptyLists(server: SimulatedNetwork.Server, showsCountry: Bool) throws {
        let addresses = addHoveringAircraft()
        network[server] = .emptyLists
        network.otherClientsRequestCount = SimulatedNetwork.dailyQuota * 8 / 10
        try whilePolling {
            poller.request.update {
                ($0.surroundings, $0.viewport) = (surroundings, showsCountry ? countryViewport : nil)
            }
            for _ in 0..<360 {
                try simulation.advance(by: 10)
                #expect(addresses.count { tracks.snapshot.tracks[$0] != nil } == 40)
            }
        }
    }

    @Test("shows distant traffic while the map is open")
    func showsDistantTraffic() throws {
        try whilePolling {
            poller.request.update {
                ($0.surroundings, $0.viewport) = (surroundings, viewport(around: denver, radius: 100))
            }
            try simulation.advance(by: 6)
            #expect(poller.mapCoverage.value == .complete)
            let time = simulation.environment.clock.now
            let area = BoundingBox(around: denver, radius: 100)
            let actualCount = network.sky.positions(at: simulation.clock.trueDate).count {
                area.contains($0.coordinate)
            }
            #expect(actualCount > 5)
            #expect(abs(tracks.snapshot.tracks(in: area, at: time).count - actualCount) < 3)

            poller.request.update { $0.viewport = nil }
            try simulation.advance(by: 5)
            #expect(poller.mapCoverage.value == .loading)
        }
    }

    @Test("divides a map of a whole country into areas, and updates all of them within the limits of the servers")
    func showsCountry() throws {
        try whilePolling {
            poller.request.update { ($0.surroundings, $0.viewport) = (surroundings, countryViewport) }
            try simulation.advance(by: 15)
            #expect(poller.mapCoverage.value == .partial)
            try simulation.advance(by: 210)
            #expect(poller.mapCoverage.value == .complete)
            let now = simulation.environment.clock.now
            let shown = tracks.snapshot.tracks(in: BoundingBox(around: Self.kansas, radius: 300), at: now)
            #expect(shown.count > 30)
            #expect(shown.allSatisfy { now - $0.timestamp < 100 })
        }
    }

    @Test("does not send a request for every step of a gesture")
    func limitsRequestsDuringGesture() throws {
        try whilePolling {
            let start = simulation.clock.uptime
            var viewport = viewport(around: denver, radius: 60)
            for _ in 0..<300 {
                viewport = viewport.panned(by: CGSize(width: 12, height: 3))
                poller.request.update { $0.viewport = viewport }
                try simulation.advance(by: 1.0 / 60)
            }
            let duration = simulation.clock.uptime - start
            #expect((2...Int(duration / 1.2) + 1).contains(requestCount), "in \(duration) seconds")
            try simulation.advance(by: 2)
            #expect(poller.mapCoverage.value == .complete)
        }
    }

    @Test("needs only one scan for the user and the map if they show the same area")
    func sharesScans() throws {
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 120)
            let countWithoutMap = requestCount
            poller.request.update { $0.viewport = viewport(around: .sanFrancisco, radius: 20) }
            try simulation.advance(by: 120)
            #expect(Double(requestCount - countWithoutMap) < Double(countWithoutMap) * 1.5)
        }
    }

    @Test("sends fewer requests if the user wants to save data")
    func respectsDataUsage() throws {
        var counts: [Int] = []
        try whilePolling {
            for dataUsage in [DataUsage.unrestricted, .reduced, .minimal] {
                let before = requestCount
                poller.request.update { ($0.viewport, $0.dataUsage) = (countryViewport, dataUsage) }
                try simulation.advance(by: 600)
                counts.append(requestCount - before)
            }
        }
        #expect(counts[0] > counts[1] * 4 / 3)
        #expect(counts[1] > counts[2] * 2)
        #expect(counts[2] > 5)
    }

    @Test("asks less often about areas without aircraft")
    func neglectsEmptyAreas() throws {
        // Both maps need the same number of areas, but one of them shows an ocean.
        let counts = try [-98, -150].map { longitude in
            let center = Coordinate(clampingLatitude: 38, longitude: longitude)
            var count = 0
            try whilePolling {
                poller.request.update { $0.viewport = viewport(around: center, radius: 600) }
                try simulation.advance(by: 120)
                count = requestCount
                try simulation.advance(by: 600)
            }
            return requestCount - count
        }
        #expect(counts[0] > counts[1] * 3)
    }

    @Test("asks less often if no aircraft is near the user, even if some are further away")
    func neglectsEmptySurroundings() throws {
        let addresses = addHoveringAircraft()
        network.sky.aircraft.removeAll {
            !addresses.contains($0.address) || $0.start.distance(to: .sanFrancisco) < 45
        }
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 120)
            let count = requestCount
            try simulation.advance(by: 600)
            #expect((30...45).contains(requestCount - count))
        }
    }

    @Test("loads areas without aircraft again before their scan is too old, also if the user wants to save data")
    func keepsEmptyAreasComplete() throws {
        try whilePolling {
            let ocean = viewport(around: Coordinate(clampingLatitude: 10, longitude: -150), radius: 600)
            poller.request.update { ($0.viewport, $0.dataUsage) = (ocean, .minimal) }
            try simulation.advance(by: 20)
            for _ in 0..<100 {
                #expect(poller.mapCoverage.value == .complete)
                try simulation.advance(by: 10)
            }
            #expect(requestCount < 30)
        }
    }

    @Test(
        "queries the map more often the closer the user looks",
        arguments: [(0.01, true, 5.0), (0.5, true, 15), (0.1, false, 22.5), (0.6, false, 60)]
    )
    func adaptsInterval(milesPerPoint: Double, isSingleArea: Bool, interval: Seconds) {
        #expect(abs(AreaPoller.interval(milesPerPoint: milesPerPoint, isSingleArea: isSingleArea) - interval) < 0.01)
    }
}
