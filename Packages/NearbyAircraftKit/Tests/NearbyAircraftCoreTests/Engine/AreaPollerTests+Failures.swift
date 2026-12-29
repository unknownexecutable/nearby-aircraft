import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// What happens if servers or single areas fail.
extension AreaPollerTests {
    /// The longest time without data about an area, since it was requested for the first time or since a later date.
    private func longestGap(
        around area: CoverageArea,
        since start: Date = .distantPast,
        where isUpdate: (SimulatedNetwork.Request) -> Bool = \.isAnswered
    ) -> Seconds {
        let requests = network.requests.filter { $0.area?.contains(area) == true }
        guard let first = requests.first else { return .infinity }
        let updates = requests.filter { isUpdate($0) && $0.date > start }
        let times = [max(start, first.date)] + updates.map(\.date) + [simulation.clock.trueDate]
        return zip(times, times.dropFirst()).map { $1.timeIntervalSince($0) }.max() ?? 0
    }

    @Test(
        "asks rarely during an outage, however large the map is, and recovers by itself",
        arguments: [SimulatedNetwork.Behavior.unreachable, .unavailable, .overloaded],
        [(true, 0), (true, 60), (false, 60)] as [(Bool, Seconds)]
    )
    func survivesOutage(behavior: SimulatedNetwork.Behavior, map: (showsCountry: Bool, timeToLoad: Seconds)) throws {
        try whilePolling {
            let (showsCountry, timeToLoad) = map
            if timeToLoad == 0 { setServers(behavior) }
            poller.request.update {
                ($0.surroundings, $0.viewport) = (surroundings, showsCountry ? countryViewport : nil)
            }
            try simulation.advance(by: timeToLoad)
            setServers(behavior)
            let countBefore = requestCount
            try simulation.advance(by: 10)
            #expect(poller.surroundingsCoverage.value == (timeToLoad == 0 ? .failing : .complete))
            try simulation.advance(by: 60)
            #expect(poller.surroundingsCoverage.value == .failing)
            #expect(poller.mapCoverage.value == (showsCountry ? .failing : .loading))
            try simulation.advance(by: 530)
            #expect((16...32).contains(requestCount - countBefore), "It asks both servers, at least once a minute.")

            setServers(.normal)
            try simulation.advance(by: 100)
            #expect(poller.surroundingsCoverage.value == .complete)
            #expect(poller.mapCoverage.value == (showsCountry ? .complete : .loading))
        }
    }

    @Test(
        "keeps the quota of one server until the end of the day if the other one is down",
        arguments: [SimulatedNetwork.Behavior.unreachable, .unresponsive, .unavailable]
    )
    func savesQuota(behavior: SimulatedNetwork.Behavior) throws {
        network[.adsbFi] = behavior
        // It is 8 p.m. in UTC.
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            for _ in 0..<7 {
                let count = network.requests(to: .adsbLol).count
                try simulation.advance(by: 1800)
                #expect(network.requests(to: .adsbLol).count >= count + 9, "It uses what the quota allows.")
            }
            let requests = network.requests(to: .adsbLol)
            #expect(requests.count < SimulatedNetwork.dailyQuota - 10)
            let intervals = zip(requests, requests.dropFirst()).map { $1.timeIntervalSince($0) }.suffix(20)
            #expect(intervals.allSatisfy { $0 < 198 }, "Every request is sent as soon as the quota allows it.")
        }
    }

    @Test(
        "shares the few requests between the user and the map if only the server with the quota works",
        arguments: [SimulatedNetwork.Behavior.unreachable, .unresponsive]
    )
    func sharesQuota(behavior: SimulatedNetwork.Behavior) throws {
        network[.adsbFi] = behavior
        try whilePolling {
            poller.request.update { ($0.surroundings, $0.viewport) = (surroundings, countryViewport) }
            try simulation.advance(by: 1800)
            let start = simulation.clock.trueDate
            for _ in 0..<(12 * 60) {
                try simulation.advance(by: 60)
                #expect(poller.surroundingsCoverage.value != .failing, "One of the servers works.")
            }
            #expect(longestGap(around: surroundings) < TrackStore.maximumTrackAge)
            let center = CoverageArea(center: Self.kansas, radius: 10)
            #expect(longestGap(around: center, since: start) < TrackStore.maximumTrackAge)
        }
    }

    @Test("goes on to load the wider surroundings if only the server with the quota works and has failed once")
    func retriesSurroundings() throws {
        network[.adsbFi] = .unreachable
        network.otherClientsRequestCount = SimulatedNetwork.dailyQuota * 8 / 10
        let isWide = { (request: SimulatedNetwork.Request) in request.isAnswered && request.area?.radius ?? 0 > 50 }
        try whilePolling {
            poller.request.update { ($0.surroundings, $0.viewport) = (surroundings, countryViewport) }
            try simulation.advance(by: 3600)
            let start = simulation.clock.trueDate
            network.unloadablePlaces = [Coordinate(clampingLatitude: 37.77, longitude: -121.4)]
            while network.requests(to: .adsbLol).filter({ $0 > start }).count < 2 { try simulation.advance(by: 10) }
            network.unloadablePlaces = []
            try simulation.advance(by: 3600)
            #expect(longestGap(around: surroundings, since: start) < 600)
            #expect(longestGap(around: surroundings, since: start, where: isWide) < 1000)
        }
    }

    @Test("keeps the closer surroundings up to date if the wider ones can never be loaded, and only one server works")
    func toleratesUnloadableSurroundings() throws {
        network[.adsbFi] = .unreachable
        network.otherClientsRequestCount = SimulatedNetwork.dailyQuota * 8 / 10
        network.unloadablePlaces = [Coordinate(clampingLatitude: 37.77, longitude: -121.4)]
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 3600)
            #expect(longestGap(around: surroundings) < TrackStore.maximumTrackAge)
        }
    }

    @Test(
        "loads the first area at once when the app is opened, even if the only server that works has used its share of the day"
    )
    func opensQuickly() throws {
        network[.adsbFi] = .unreachable
        // It is 8 p.m. in UTC, so five sixths of the quota may have been used.
        network.otherClientsRequestCount = SimulatedNetwork.dailyQuota * 9 / 10
        for _ in 0..<3 {
            try whilePolling {
                poller.request.update { $0.surroundings = surroundings }
                try simulation.advance(by: 1.5)
                #expect(poller.surroundingsCoverage.value == .complete)
            }
            try simulation.advance(by: 600)
        }
        #expect(network.requests(to: .adsbLol).count == 3)
    }

    @Test("asks the other server at once if one fails", arguments: [SimulatedNetwork.Server.adsbLol, .adsbFi])
    func replacesFailedServer(server: SimulatedNetwork.Server) throws {
        network[server] = .unreachable
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 1.5)
            #expect(poller.surroundingsCoverage.value == .complete)
        }
    }

    @Test("loads a large map almost as fast if one of the servers does not respond")
    func toleratesUnresponsiveServer() throws {
        network[.adsbLol] = .unresponsive
        try whilePolling {
            poller.request.update { $0.viewport = countryViewport }
            try simulation.advance(by: 45)
            #expect(poller.mapCoverage.value == .complete)
        }
    }

    @Test("also loads long lists over a very slow connection", arguments: [8000, 16_000] as [Double])
    func toleratesSlowConnection(bandwidth: Double) throws {
        network.sky = SimulatedSky(count: 500, around: .sanFrancisco, radius: 75, seed: 1)
        network.bandwidth = bandwidth
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 30)
            #expect(poller.surroundingsCoverage.value == .complete)
            #expect(tracks.snapshot.tracks.count > 400)
            try simulation.advance(by: 300)
            #expect(poller.surroundingsCoverage.value == .complete)
            #expect(longestGap(around: surroundings) < 60)
        }
    }

    @Test("does not finish the download of an area that the user has left, if it takes long")
    func leavesArea() throws {
        network.sky = SimulatedSky(count: 1200, around: denver, radius: 90, seed: 1)
        network.bandwidth = 6000
        try whilePolling {
            poller.request.update { $0.viewport = viewport(around: denver, radius: 60) }
            try simulation.advance(by: 3)
            #expect(poller.mapCoverage.value == .loading)
            poller.request.update { $0.viewport = viewport(around: .sanFrancisco, radius: 60) }
            try simulation.advance(by: 3.5)
            #expect(poller.mapCoverage.value == .complete, "The servers are not to blame, so there is no pause.")
        }
    }

    @Test("does not take a short pause of a server for a failure")
    func toleratesPause() throws {
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 30)
            network.otherClientsRequestCount = SimulatedNetwork.dailyQuota * 9 / 10
            network[.adsbFi] = .overloaded
            try simulation.advance(by: 6)
            network[.adsbFi] = .normal
            for _ in 0..<12 {
                try simulation.advance(by: 5)
                #expect(poller.surroundingsCoverage.value == .complete)
            }
        }
    }

    @Test("does not let areas block the others that can never be loaded", arguments: [1, 4], [true, false])
    func toleratesUnloadableAreas(count: Int, beginsWithMap: Bool) throws {
        network.unloadablePlaces = ([-116, -108, -92, -84] as [Degrees]).prefix(count).map {
            Coordinate(clampingLatitude: 39, longitude: $0)
        }
        try whilePolling {
            poller.request.update {
                ($0.surroundings, $0.viewport) = (surroundings, beginsWithMap ? countryViewport : nil)
            }
            try simulation.advance(by: 30)
            poller.request.update { $0.viewport = countryViewport }
            try simulation.advance(by: 570)
            #expect(poller.surroundingsCoverage.value == .complete)
            #expect(poller.mapCoverage.value == .partial)
            #expect(longestGap(around: surroundings) < 90)
            let texas = Coordinate(clampingLatitude: 34, longitude: -100)
            #expect(longestGap(around: CoverageArea(center: texas, radius: 10)) < 150)
        }
    }

    @Test("keeps the surroundings up to date while the map shows a place that can never be loaded")
    func toleratesUnloadableMap() throws {
        network.unloadablePlaces = [denver]
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 30)
            poller.request.update { $0.viewport = viewport(around: denver, radius: 40) }
            try simulation.advance(by: 600)
            #expect(poller.surroundingsCoverage.value == .complete)
            #expect(poller.mapCoverage.value == .failing)
            #expect(longestGap(around: surroundings) < 40)
        }
    }

    @Test("loads an area later that has failed, even if the servers are hardly fast enough for the map")
    func retriesFailedArea() throws {
        setServers(.slow)
        network.unloadablePlaces = [denver]
        try whilePolling {
            poller.request.update { ($0.surroundings, $0.viewport) = (surroundings, countryViewport) }
            try simulation.advance(by: 100)
            #expect(poller.mapCoverage.value == .partial)
            network.unloadablePlaces = []
            try simulation.advance(by: 200)
            #expect(poller.mapCoverage.value == .complete)
        }
    }

    @Test("keeps looking for aircraft near the user if the server without a quota sends empty lists")
    func looksForFirstAircraft() throws {
        network.sky.aircraft = []
        network[.adsbFi] = .emptyLists
        network.otherClientsRequestCount = SimulatedNetwork.dailyQuota * 8 / 10
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 3600)
            #expect(longestGap(around: surroundings) { $0.server == .adsbLol && $0.isAnswered } < 480)
        }
    }

    @Test("does not ask more often if the lists of the servers are late")
    func toleratesLateLists() throws {
        setServers(.late)
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 60)
            #expect((10...13).contains(requestCount))
            #expect(poller.surroundingsCoverage.value == .complete)
        }
    }

    @Test(
        "asks as often as before after a single empty list, which can be a coincidence",
        arguments: [.unreachable, .emptyLists] as [SimulatedNetwork.Behavior]
    )
    func toleratesEmptyList(otherServer: SimulatedNetwork.Behavior) throws {
        network[.adsbLol] = otherServer
        let isWide = { (request: SimulatedNetwork.Request) in
            request.server == .adsbFi && request.isAnswered && request.area?.radius ?? 0 > 50
        }
        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 100)
            let count = network.requests.count(where: isWide)
            network[.adsbFi] = .emptyLists
            while network.requests.count(where: isWide) == count { try simulation.advance(by: 1) }
            network[.adsbFi] = .normal
            try simulation.advance(by: 200)
            #expect(longestGap(around: surroundings, where: isWide) < 70)
        }
    }

    @Test("does not take a single failure for an outage")
    func toleratesFailure() throws {
        try whilePolling {
            setServers(.unreachable)
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 1.5)
            #expect(requestCount > 0)
            #expect(poller.surroundingsCoverage.value == .loading)
            try simulation.advance(by: 10)
            #expect(poller.surroundingsCoverage.value == .failing)
        }
    }

    @Test("tries again at once when the device is online again")
    func retries() throws {
        try whilePolling {
            setServers(.unreachable)
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: 600)
            #expect(poller.surroundingsCoverage.value == .failing)
            setServers(.normal)
            try simulation.run { [gateway] in await gateway.deviceDidConnect() }
            try simulation.advance(by: 3)
            #expect(poller.surroundingsCoverage.value == .complete)
        }
    }

    /// Set `CHAOS_SEEDS` to search for rare mistakes.
    private static let seedCount = ProcessInfo.processInfo.environment["CHAOS_SEEDS"].flatMap(UInt64.init) ?? 4

    @Test(
        "keeps every area up to date that can be loaded, and never asks too often, whatever fails",
        arguments: 1...Self.seedCount
    )
    func survivesRandomFailures(seed: UInt64) throws {
        var random = SeededGenerator(seed: seed)
        func anyOf<Value>(_ values: [Value]) -> Value { values[Int.random(in: values.indices, using: &random)] }

        let places = (0..<anyOf([0, 1, 1, 2])).map { _ in
            Coordinate(
                clampingLatitude: .random(in: 32...44, using: &random),
                longitude: .random(in: -112 ... -84, using: &random)
            )
        }
        network.sky = SimulatedSky(count: 100, around: Self.kansas, radius: 1300, seed: seed)
        network.unloadablePlaces = places
        network.failureRate = anyOf([0, 0, 0.05])
        let brokenServer = anyOf([nil, nil, SimulatedNetwork.Server.adsbLol, .adsbFi])
        let outages = [SimulatedNetwork.Behavior.unreachable, .unresponsive, .unavailable, .overloaded]
        if let brokenServer { network[brokenServer] = anyOf(outages + [.emptyLists, .late]) }
        let map = anyOf([nil, countryViewport] + (places + [denver]).map { viewport(around: $0, radius: 40) })
        // The later it is, the more of its daily quota may have been used.
        try simulation.advance(by: .random(in: 0...86_400, using: &random))

        try whilePolling {
            poller.request.update { $0.surroundings = surroundings }
            try simulation.advance(by: anyOf([0, 60]))
            poller.request.update { $0.viewport = map }
            try simulation.advance(by: 3600)

            if brokenServer == .adsbFi {
                // There are just enough requests for the surroundings and the center of the map, and none to make up for one that
                // fails by chance.
                let isLate = network[.adsbFi] == .late
                let gap = longestGap(around: surroundings) { request in
                    (isLate || request.server == .adsbLol) && (request.isAnswered || network.failureRate > 0)
                }
                #expect(gap < TrackStore.maximumTrackAge)
            } else {
                let isLate = brokenServer.map { network[$0] == .late } ?? false
                let areas = Set(network.requests.compactMap(\.area)).filter { !places.contains(where: $0.contains) }
                for area in areas {
                    let gap = longestGap(around: area) { $0.isAnswered && (isLate || $0.server != brokenServer) }
                    #expect(gap < TrackStore.maximumTrackAge, "\(area)")
                }
            }
            #expect(isQuotaSpreadOverDay())

            setServers(anyOf(outages))
            let start = simulation.clock.trueDate
            try simulation.advance(by: 600)
            for server in [SimulatedNetwork.Server.adsbLol, .adsbFi] {
                #expect(network.requests(to: server).count { $0 >= start } < 20, "\(server)")
            }
        }
    }

    /// Whether adsb.lol has never received more than its share of the day and a tenth of the quota.
    private func isQuotaSpreadOverDay() -> Bool {
        let days = Dictionary(grouping: network.requests(to: .adsbLol).map(\.timeIntervalSince1970)) {
            ($0 / 86_400).rounded(.down)
        }
        return days.allSatisfy { day, times in
            times.enumerated().allSatisfy { index, time in
                Double(index) < Double(SimulatedNetwork.dailyQuota) * (0.1 + time / 86_400 - day)
            }
        }
    }
}
