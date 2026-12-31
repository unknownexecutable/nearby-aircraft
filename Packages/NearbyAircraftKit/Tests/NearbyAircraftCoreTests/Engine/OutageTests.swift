import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// What the engine does while the servers or the device have no connection. ``AreaPollerTests`` count the requests.
@Suite("Outage")
struct OutageTests {
    private let device: TestDevice

    init() throws { device = try TestDevice() }

    @Test("reports an outage, keeps the last aircraft for a while, and recovers by itself")
    func survivesOutage() throws {
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 20)
            device.setPositionServers(.unreachable)
            try device.advance(by: 90)
            #expect(core.surroundingsCoverage.value == .failing)
            #expect(try #require(core.scene.value).flights.isEmpty == false)
            device.setPositionServers(.normal)
            try device.advance(by: 70)
            #expect(core.surroundingsCoverage.value == .complete)
        }
        #expect(device.network.violations.isEmpty)
    }

    @Test("shows and counts no aircraft that it has not received for a long time")
    func forgetsOldAircraft() throws {
        let start = LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: 0, y: 100))
        let aircraft = SimulatedAircraft(
            address: .test,
            callsign: "SWA1",
            start: start,
            heading: 180,
            groundSpeed: 200,
            altitude: 5000
        )
        let device = try TestDevice(sky: SimulatedSky(aircraft: [aircraft]))
        let core = device.makeCore()
        let size = CGSize(width: 400, height: 800)
        core.setMapRequest(MapRequest(viewport: MapViewport(around: .sanFrancisco, radius: 150, size: size)))
        try device.run(core) {
            try device.advance(by: 10)
            #expect(core.mapPicture.value?.aircraft.count == 1)
        }
        device.setPositionServers(.unreachable)
        // By now it would be over San Francisco.
        try device.advance(by: 1800)
        try device.run(core) {
            try device.advance(by: 0.1)
            #expect(core.mapPicture.value?.aircraft.isEmpty == true)
            #expect(core.scene.value?.flights.isEmpty == true)
        }
        #expect(core.spotterLog.today.value.aircraftCount == 0)
    }

    @Test("removes the aircraft one after the other while there is no connection")
    func removesOldAircraft() throws {
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 20)
            device.setPositionServers(.unreachable)
            try device.advance(by: 300)
            #expect(try #require(core.scene.value).flights.isEmpty == false)
            try device.advance(by: 300)
            #expect(core.tracks.value.tracks.isEmpty)
            #expect(try #require(core.scene.value).flights.isEmpty)
        }
    }

    @Test("loads everything that is missing as soon as the device is online again")
    func recovers() throws {
        let seattle = SimulatedAircraft(
            address: AircraftAddress(rawValue: 0xA00009),
            callsign: "ASA9",
            start: Coordinate(clampingLatitude: 47, longitude: -122),
            heading: 180,
            groundSpeed: 300,
            altitude: 20_000
        )
        device.network.sky.aircraft.append(seattle)
        device.network.routes = ["ASA9": ["SEA", "SFO"]]
        let core = device.makeCore()
        let airport = try #require(Atlas.bundled.airport("SEA"))
        let sky = Locked<SkyConditions?>(nil)
        let board = Locked(AirportBoard())
        let details = Locked<FlightDetails?>(nil)
        let pages = [
            core.environment.startTask { for await new in core.skyConditions() { sky.withLock { $0 = new } } },
            core.environment.startTask {
                for await new in core.airportBoard(of: airport) { board.withLock { $0 = new } }
            },
            core.environment.startTask {
                for await new in core.flightDetails(of: seattle.address) { details.withLock { $0 = new } }
            },
        ]
        for server in SimulatedNetwork.Server.allCases { device.network[server] = .unreachable }
        core.setMapRequest(
            MapRequest(viewport: MapViewport(around: seattle.start, radius: 40, size: CGSize(width: 400, height: 800)))
        )
        try device.run(core) {
            _ = try device.simulation.run { try await core.follower.follow("ASA9") }
            try device.advance(by: 1000)
            #expect(core.surroundingsCoverage.value == .failing)
            #expect(core.mapCoverage.value == .failing)
            #expect(core.follower.flight.value?.status == .noConnection)
            #expect(board.value.coverage == .failing)
            #expect(details.value?.reception == .noConnection)
            #expect(sky.value?.cloudBase == nil)

            for server in SimulatedNetwork.Server.allCases { device.network[server] = .normal }
            try device.simulation.run { await core.deviceDidConnect() }
            try device.advance(by: 12)
            #expect(core.surroundingsCoverage.value == .complete)
            #expect(core.mapCoverage.value == .complete)
            #expect(core.baseMap.value?.missingParts == [])
            #expect(core.follower.flight.value?.status == .airborne)
            #expect(board.value.coverage == .complete)
            #expect(board.value.weather != nil)
            #expect(details.value?.reception == .received)
            #expect(details.value?.route != .unavailable)
            #expect(sky.value?.spaceStationPass != nil)
        }
        for page in pages { page.cancel() }
        try device.simulation.run { for page in pages { await page.value } }
        #expect(device.network.violations.isEmpty)
    }
}
