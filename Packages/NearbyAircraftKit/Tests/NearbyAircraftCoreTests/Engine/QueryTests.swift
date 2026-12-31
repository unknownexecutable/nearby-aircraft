import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Queries of the user")
struct QueryTests {
    private let device: TestDevice
    private let core: AircraftCore

    init() throws {
        device = try TestDevice()
        core = device.makeCore()
    }

    private func addAircraft(
        _ callsign: ShortCode,
        address: AircraftAddress = AircraftAddress(rawValue: 0x7C1234),
        registration: ShortCode = .empty,
        at start: Coordinate,
        isOnGround: Bool = false,
        isMilitary: Bool = false
    ) {
        device.network.sky.aircraft.append(
            SimulatedAircraft(
                address: address,
                callsign: callsign,
                registration: registration,
                type: "A388",
                start: start,
                heading: 60,
                groundSpeed: 480,
                altitude: 36_000,
                isOnGround: isOnGround,
                isMilitary: isMilitary,
                squawk: Squawk(rawValue: 0o3456)
            )
        )
    }

    // MARK: Search

    private func searchWorldwide(_ text: String) throws -> [Track] {
        try device.simulation.run { [core] in try await core.searchWorldwide(text) }
    }

    @Test(
        "find an aircraft on the other side of the world",
        arguments: ["qantas 12", "QF12", "vh-oqa", "7c1234", "3456"]
    )
    func findsAircraft(text: String) throws {
        addAircraft("QFA12", registration: "VH-OQA", at: Coordinate(clampingLatitude: -33, longitude: 150))
        #expect(core.search(text).isEmpty)
        #expect(try searchWorldwide(text).map(\.callsign) == ["QFA12"])
        #expect(!core.search(text).isEmpty, "The aircraft is known from now on.")
        #expect(device.network.violations.isEmpty)
    }

    @Test("find all flights that a number can mean")
    func findsAllFlights() throws {
        let start = Coordinate(clampingLatitude: 40, longitude: -100)
        for (index, callsign) in (["SKW3456", "RPA3456", "UAL3457"] as [ShortCode]).enumerated() {
            addAircraft(callsign, address: AircraftAddress(rawValue: UInt32(index + 1)), at: start)
        }
        #expect(try Set(searchWorldwide("UA 3456").map(\.callsign)) == ["SKW3456", "RPA3456"])
    }

    @Test("tell a flight that does not exist from a search that failed")
    func reportsFailure() throws {
        #expect(try searchWorldwide("ZZZ999").isEmpty)
        #expect(throws: FeedError.unsupportedQuery) { try searchWorldwide("heathrow") }
        device.setPositionServers(.unreachable)
        #expect(throws: FeedError.noResponse) { try searchWorldwide("SWA9999") }
    }

    // MARK: History

    @Test("know the path of an aircraft, with a point every ten seconds")
    func findsHistory() throws {
        try device.run(core) { try device.advance(by: 120) }
        let track = try #require(core.scene.value?.flights.first?.track)
        let history = try device.simulation.run { [core] in await core.history(of: track.address) }
        #expect((8...12).contains(history.count))
        for (point, next) in zip(history, history.dropFirst()) { #expect(next.timestamp - point.timestamp >= 9) }
        #expect(try #require(history.last).position.distance(to: track.position) < 2)
    }

    // MARK: Military aircraft

    @Test("find the nearest military aircraft up to a distance of 400 miles")
    func findsMilitaryAircraft() throws {
        func nearest() throws -> Track? {
            try device.simulation.run { [core] in try await core.nearestMilitaryAircraft(to: .sanFrancisco) }
        }
        device.network.sky.aircraft = []
        #expect(try nearest() == nil)
        addAircraft("RCH1", at: Coordinate(clampingLatitude: 30, longitude: -150), isMilitary: true)
        #expect(try nearest() == nil)
        addAircraft("SWA1", at: .sanFrancisco)
        addAircraft("RCH3", at: .sanFrancisco, isOnGround: true, isMilitary: true)
        addAircraft("RCH2", at: Coordinate(clampingLatitude: 37, longitude: -119), isMilitary: true)
        #expect(try nearest()?.callsign == "RCH2")
    }

    // MARK: Sky

    @Test("know the clouds above a location")
    func findsClouds() throws {
        func cloudBase() throws -> Feet? {
            try device.simulation.run { [core] in try await core.weather(near: .sanFrancisco) }.cloudBase
        }
        let first = try cloudBase()
        let url = try #require(device.network.requestedURLs(since: .distantPast).last)
        #expect(url.absoluteString.hasSuffix("bbox=37.1,-123.3,38.5,-121.5"), "about 40 miles in each direction")
        device.network[.weather] = .unreachable
        #expect(try cloudBase() == first, "The last report is still valid.")
        #expect(device.network.requests(to: .weather).count == 1)
        try device.advance(by: 86_400)
        #expect(throws: FeedError.noResponse) { try cloudBase() }
    }

    @Test("know the next visible pass of the Space Station, and load its orbit once a day")
    func findsSpaceStation() throws {
        func nextPass() throws -> SpaceStationPass? {
            try device.simulation.run { [core] in try await core.nextSpaceStationPass(over: .sanFrancisco) }
        }
        let pass = try #require(try nextPass())
        #expect(pass.points.count >= 5)
        #expect(pass.peak.elevation >= 19.5)
        #expect(pass.points.allSatisfy { $0.date > core.environment.clock.date })
        try device.advance(by: 3600)
        #expect(try nextPass() != nil)
        #expect(device.network.requests(to: .orbits).count == 1)
        #expect(device.network.violations.isEmpty)

        device.network[.orbits] = .unreachable
        try device.advance(by: 10 * 86_400)
        #expect(try nextPass() != nil, "After ten days, the orbit is still good enough.")
        try device.advance(by: 10 * 86_400)
        #expect(throws: FeedError.noResponse) { try nextPass() }
    }

    @Test("load the conditions around the user again after a minute if something is missing")
    func retriesSkyConditions() throws {
        device.network[.weather] = .unreachable
        let conditions = Locked<[SkyConditions]>([])
        let stream = core.skyConditions()
        let task = core.environment.startTask {
            for await value in stream { conditions.withLock { $0.append(value) } }
        }
        try device.advance(by: 50)
        #expect(conditions.value.count == 1)
        try device.advance(by: 20)
        #expect(conditions.value.count == 2)
        task.cancel()
    }

    @Test("know the conditions around the user, and load them again after five minutes or a long way")
    func updatesSkyConditions() throws {
        let conditions = Locked<[SkyConditions]>([])
        let stream = core.skyConditions()
        let task = core.environment.startTask {
            for await value in stream { conditions.withLock { $0.append(value) } }
        }
        try device.advance(by: 290)
        #expect(conditions.value.count == 1)
        #expect(conditions.value.first?.spaceStationPass != nil)
        #expect(conditions.value.first?.militaryAircraft != nil)
        core.setLocation(.known(Coordinate(clampingLatitude: 37.8, longitude: -122.4)))
        try device.advance(by: 5)
        #expect(conditions.value.count == 1)
        try device.advance(by: 15)
        #expect(conditions.value.count == 2)

        let losAngeles = Coordinate(clampingLatitude: 34, longitude: -118.2)
        core.setLocation(.known(losAngeles))
        try device.advance(by: 15)
        #expect(conditions.value.count == 3)
        #expect(conditions.value.last?.location == losAngeles)
        core.setLocation(.denied)
        try device.advance(by: 600)
        #expect(conditions.value.count == 3)
        task.cancel()
        #expect(device.network.violations.isEmpty)
    }
}
