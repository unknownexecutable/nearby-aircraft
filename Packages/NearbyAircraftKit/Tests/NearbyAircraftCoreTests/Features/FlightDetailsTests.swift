import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// The user is in San Francisco and looks at the only aircraft in the sky, which is near Fresno.
@Suite("Flight details")
struct FlightDetailsTests {
    private let device: TestDevice
    private let core: AircraftCore

    init() throws {
        device = try TestDevice()
        core = device.makeCore()
    }

    private func setAircraft(_ callsign: ShortCode, heading: Degrees, route: [String]? = nil) {
        let aircraft = SimulatedAircraft(
            address: .test,
            callsign: callsign,
            registration: "N8541W",
            start: Coordinate(clampingLatitude: 36.9, longitude: -120),
            heading: heading,
            groundSpeed: 440,
            altitude: 33_000
        )
        device.network.sky = SimulatedSky(aircraft: [aircraft])
        if let route { device.network.routes = [callsign.string: route] }
    }

    /// Returns what is displayed after some time.
    private func details(after duration: Seconds = 8, of address: AircraftAddress = .test) throws -> FlightDetails {
        let latest = Locked<FlightDetails?>(nil)
        let stream = core.flightDetails(of: address)
        let task = core.environment.startTask {
            for await details in stream { latest.withLock { $0 = details } }
        }
        try device.advance(by: duration)
        task.cancel()
        return try #require(latest.value)
    }

    @Test("contain the aircraft, its airline, its route and its instruments")
    func containsEverything() throws {
        setAircraft("SWA535", heading: 320, route: ["LAX", "SFO"])
        let details = try details()
        #expect(details.track?.callsign == "SWA535")
        #expect(details.reception == .received)
        #expect(details.country == "US")
        #expect(details.airline?.name == "Southwest Airlines")
        #expect(details.flightNumber == "WN535")
        #expect(details.track?.details?.model == "BOEING 737-800")
        #expect(details.instruments?.indicatedAirspeed == 251)

        guard case .found(let route, let leg) = details.route else {
            Issue.record("\(details.route)")
            return
        }
        #expect(route.stops.map(\.iata) == ["LAX", "SFO"])
        #expect(leg.destination.city == "San Francisco")
        #expect((60..<160).contains(leg.remainingDistance))
        #expect(try #require(leg.arrivalTime) - core.environment.clock.now > 600)
    }

    @Test(
        "contain the flight number that is on the ticket",
        arguments: [("BAW0286", "BA286"), ("ENY4512", "AA4512"), ("SKW4739", nil), ("BAW4K", nil)]
            as [(ShortCode, String?)]
    )
    func knowsFlightNumber(callsign: ShortCode, flightNumber: String?) throws {
        setAircraft(callsign, heading: 320)
        #expect(try details().flightNumber == flightNumber)
    }

    @Test("stay up to date, and load the route only once")
    func staysUpToDate() throws {
        setAircraft("SWA535", heading: 320, route: ["LAX", "SFO"])
        let first = try #require(details().track)
        let second = try #require(details(after: 60).track)
        #expect(first.position.distance(to: second.position) > 5)
        #expect(device.network.requests(to: .routes).count == 1)
        #expect(device.network.violations.isEmpty)
    }

    @Test(
        "work for a flight without a route",
        arguments: [("SWA999", .notFound), ("N123AB", .notApplicable)] as [(ShortCode, FlightDetails.Route)]
    )
    func handlesMissingRoute(callsign: ShortCode, route: FlightDetails.Route) throws {
        setAircraft(callsign, heading: 90)
        let details = try details(after: 30)
        #expect(details.route == route)
        #expect(details.reception == .received)
        #expect(device.network.requests(to: .routes).count <= 1)
    }

    @Test("use a stored route for a week", arguments: [(6, 1), (8, 2)])
    func storeRoute(days: Double, requestCount: Int) throws {
        setAircraft("SWA535", heading: 320, route: ["LAX", "SFO"])
        _ = try details()
        try device.advance(by: days * 86_400)
        _ = try details()
        #expect(device.network.requests(to: .routes).count == requestCount)
    }

    @Test("mark a route as implausible if the aircraft is somewhere else")
    func rejectsImplausibleRoute() throws {
        setAircraft("JBU535", heading: 90, route: ["JFK", "LHR"])
        #expect(try details().route == .implausible)
    }

    @Test("load the route later if the server does not respond")
    func survivesOutage() throws {
        setAircraft("SWA535", heading: 320, route: ["LAX", "SFO"])
        device.network[.routes] = .unreachable
        #expect(try details().route == .unavailable)
        device.network[.routes] = .normal
        guard case .found = try details().route else {
            Issue.record("There is no route.")
            return
        }
    }

    @Test("load the route as soon as the device is online again")
    func retriesWhenOnline() throws {
        setAircraft("SWA535", heading: 320, route: ["LAX", "SFO"])
        device.network[.routes] = .unreachable
        let routes = Locked<[FlightDetails.Route]>([])
        let stream = core.flightDetails(of: .test)
        let task = core.environment.startTask {
            for await details in stream { routes.withLock { $0.append(details.route) } }
        }
        try device.advance(by: 10)
        #expect(routes.value.last == .unavailable)
        device.network[.routes] = .normal
        try device.simulation.run { [core] in await core.deviceDidConnect() }
        try device.advance(by: 3)
        guard case .found = routes.value.last else {
            Issue.record("\(String(describing: routes.value.last))")
            return
        }
        task.cancel()
    }

    @Test("wait a minute before they ask for the route again")
    func limitsRetries() throws {
        setAircraft("SWA535", heading: 320, route: ["LAX", "SFO"])
        device.network[.routes] = .unreachable
        _ = try details(after: 50)
        #expect(device.network.requests(to: .routes).count == 1)
        _ = try details(after: 100)
        #expect(device.network.requests(to: .routes).count == 3)
    }

    @Test("do not let an aircraft fly on forever after it has disappeared")
    func stopsPrediction() throws {
        func remainingDistance(after duration: Seconds) throws -> NauticalMiles {
            guard case .found(_, let leg) = try details(after: duration).route else { throw FeedError.notFound }
            return leg.remainingDistance
        }
        setAircraft("SWA535", heading: 320, route: ["LAX", "SFO"])
        let distance = try remainingDistance(after: 8)
        device.network.sky.aircraft = []
        #expect(try remainingDistance(after: 400) > distance - 20)
    }

    @Test("say that an aircraft is no longer received, and keep what is known about it")
    func handlesLostAircraft() throws {
        setAircraft("SWA535", heading: 320)
        #expect(try details().reception == .received)
        device.network.sky.aircraft = []
        let details = try details(after: 120)
        #expect(details.reception == .notReceived)
        #expect(details.track?.callsign == "SWA535")
        #expect(details.instruments == nil)
    }

    @Test("do not say that an aircraft is not received while there is no connection")
    func reportsLostConnection() throws {
        setAircraft("SWA535", heading: 320)
        #expect(try details().reception == .received)
        device.setPositionServers(.unreachable)
        let details = try details(after: 120)
        #expect(details.reception == .noConnection)
        #expect(details.track?.callsign == "SWA535")
    }

    @Test("are loaded at once, even if the servers did not respond a moment ago")
    func ignoresPause() throws {
        setAircraft("SWA535", heading: 320)
        device.setPositionServers(.unreachable)
        _ = try details(after: 40)
        device.setPositionServers(.normal)
        #expect(try details(after: 3).reception == .received)
    }

    @Test("say that an aircraft is not received, but only after the servers have responded")
    func handlesUnknownAircraft() throws {
        device.network[.adsbLol] = .slow
        device.network[.adsbFi] = .slow
        #expect(try details(after: 0.5).reception == .unknown)
        let details = try details(after: 12)
        #expect(details.reception == .notReceived)
        #expect(details.track == nil)

        device.setPositionServers(.unreachable)
        #expect(try self.details(of: AircraftAddress(rawValue: 0xFFFFFF)).reception == .noConnection)
    }
}
