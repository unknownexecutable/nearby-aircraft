import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Search", .onSimulatedPhone)
struct SearchModelTests {
    private let phone: SimulatedPhone

    init() throws {
        let aircraft = SimulatedAircraft(
            address: .test,
            callsign: "SWA535",
            start: Coordinate(clampingLatitude: 50, longitude: 8),
            heading: 0,
            groundSpeed: 400,
            altitude: 30_000
        )
        phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [aircraft]))
    }

    private func withSearch(_ body: @escaping @MainActor @Sendable (SearchModel) async throws -> Void) throws {
        try phone.run { [phone] in
            phone.app.tab = .search
            phone.openApp()
            try await phone.wait(5)
            try await body(phone.app.search)
        }
    }

    @Test("begins as soon as the user pauses while typing")
    func waitsForPause() throws {
        try withSearch { [phone] search in
            for text in ["K", "KL", "KLA", "KLAX"] {
                search.text = text
                try await phone.wait(0.05)
                #expect(search.results.isEmpty)
            }
            try await phone.wait(0.1)
            guard case .airport(let airport) = search.results.first else { throw Unexpected() }
            #expect(airport.iata == "LAX")
            #expect(!search.hasNoResults)
        }
    }

    @Test("finds the flights that a followed one could be if nobody receives it")
    func suggestsOtherFlights() throws {
        phone.device.network.sky.aircraft[0].callsign = "SKW3456"
        try phone.run { [phone] in
            phone.openApp()
            #expect(try await phone.app.core.follower.follow("UA 3456"))
            try await phone.wait(20)
            let flight = try #require(phone.app.core.follower.flight.value)
            #expect(flight.track == nil)
            await phone.app.search(for: flight.name)
            #expect(phone.app.tab == .search)
            guard case .finished(let tracks) = phone.app.search.worldwideSearch else { throw Unexpected() }
            #expect(tracks.map(\.callsign) == ["SKW3456"])
        }
    }

    @Test("says that there are no results only after it has finished")
    func admitsFailure() throws {
        try withSearch { [phone] search in
            #expect(!search.hasNoResults)
            search.text = "qqqqqqq"
            #expect(!search.hasNoResults)
            try await phone.wait(0.2)
            #expect(search.hasNoResults)
            search.text = "N999ZZ"
            async let worldwideSearch: Void = search.searchWorldwide()
            try await phone.wait(0.2)
            await worldwideSearch
            guard case .finished(let tracks) = search.worldwideSearch else { throw Unexpected() }
            #expect(tracks.isEmpty)
            #expect(search.hasNoResults)
        }
    }

    @Test("lists an aircraft only once if both the app and the servers have found it")
    func combinesResults() throws {
        phone.device.network.sky.aircraft[0].start = .sanFrancisco
        try withSearch { [phone] search in
            search.text = "SWA535"
            try await phone.wait(0.2)
            #expect(search.results.count == 1)
            await search.searchWorldwide()
            guard case .finished(let tracks) = search.worldwideSearch else { throw Unexpected() }
            #expect(tracks.count == 1)
            #expect(search.results.isEmpty)
            #expect(!search.hasNoResults)
        }
    }

    @Test("asks the servers for a flight anywhere in the world")
    func searchesWorldwide() throws {
        try withSearch { search in
            search.text = "WN535"
            await search.searchWorldwide()
            guard case .finished(let tracks) = search.worldwideSearch else { throw Unexpected() }
            #expect(tracks.map(\.address) == [.test])

            search.text = "San Francisco"
            await search.searchWorldwide()
            guard case .idle = search.worldwideSearch else { throw Unexpected() }

            phone.device.setPositionServers(.unreachable)
            search.text = "WN535"
            await search.searchWorldwide()
            guard case .failed = search.worldwideSearch else { throw Unexpected() }
        }
    }

    @Test("ignores the answer for a text that has changed in the meantime")
    func ignoresOldAnswer() throws {
        try withSearch { [phone] search in
            search.text = "WN535"
            async let worldwideSearch: Void = search.searchWorldwide()
            try await phone.wait(0.01)
            guard case .running = search.worldwideSearch else { throw Unexpected() }
            search.text = "KLAX"
            await worldwideSearch
            guard case .idle = search.worldwideSearch else { throw Unexpected() }
        }
    }

    private struct Unexpected: Error {}
}
