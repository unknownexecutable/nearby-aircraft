import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// The user is in San Francisco and looks at the airport of Denver.
@Suite("Airport board")
struct AirportBoardTests {
    private let device: TestDevice
    private let core: AircraftCore
    private let airport: Atlas.Airport

    init() throws {
        device = try TestDevice()
        core = device.makeCore()
        airport = try #require(Atlas.bundled.airport("DEN"))
    }

    private func aircraft(
        _ callsign: ShortCode,
        at point: LocalPoint,
        heading: Degrees,
        groundSpeed: Knots,
        height: Feet,
        verticalRate: FeetPerMinute = 0
    ) -> SimulatedAircraft {
        SimulatedAircraft(
            address: AircraftAddress(rawValue: UInt32(callsign[3])),
            callsign: callsign,
            start: LocalProjection(center: airport.coordinate).coordinate(of: point),
            heading: heading,
            groundSpeed: groundSpeed,
            altitude: airport.elevation + height,
            verticalRate: verticalRate,
            isOnGround: height == 0
        )
    }

    /// Returns the boards that are displayed within some time.
    private func boards(for duration: Seconds, of airport: Atlas.Airport? = nil) throws -> [AirportBoard] {
        let boards = Locked<[AirportBoard]>([])
        let stream = core.airportBoard(of: airport ?? self.airport)
        let task = core.environment.startTask {
            for await board in stream { boards.withLock { $0.append(board) } }
        }
        try device.advance(by: duration)
        task.cancel()
        return boards.value
    }

    @Test("shows the weather, the arrivals and the departures")
    func showsTraffic() throws {
        device.network.sky = SimulatedSky(aircraft: [
            try .approaching("DEN 16R", callsign: "UAL1"),
            aircraft(
                "SWA2",
                at: LocalPoint(x: 0, y: 6),
                heading: 10,
                groundSpeed: 220,
                height: 2500,
                verticalRate: 2200
            ),
            aircraft("FFT3", at: LocalPoint(x: 0.3, y: 0.2), heading: 90, groundSpeed: 0, height: 0),
            // Crosses the airport on its way to somewhere else.
            aircraft("DAL4", at: LocalPoint(x: -8, y: 5), heading: 90, groundSpeed: 480, height: 31_000),
        ])
        let board = try #require(boards(for: 15).last)
        #expect(board.arrivals.map(\.track.name) == ["UAL1"])
        #expect(board.landingRunways == ["16R"])
        #expect(board.departures.map(\.track.name) == ["SWA2"])
        #expect(board.groundCount == 1)

        let remainingTime = try #require(board.arrivals.first).time - core.environment.clock.now
        #expect((120..<230).contains(remainingTime), "9 miles at 150 knots, seen some seconds ago")

        let weather = try #require(board.weather)
        #expect(weather.windDirection == 290)
        #expect(weather.gustSpeed == 24)
        #expect(weather.flightCategory == .marginalVisual)
        #expect(device.network.violations.isEmpty)
    }

    @Test(
        "shows an arrival only at the airport where the aircraft will land",
        arguments: [("BFI 14R", "SEA"), ("TEB 19", "LGA"), ("TEB 19", "EWR"), ("LBG 03", "CDG")]
    )
    func distinguishesArrivals(runway: String, neighbor: ShortCode) throws {
        var aircraft = try SimulatedAircraft.approaching(runway, callsign: "EJA1")
        aircraft.type = "C68A"
        device.network.sky = SimulatedSky(aircraft: [aircraft])
        let airport = try #require(Atlas.bundled.airport(ShortCode(String(runway.prefix(3)))))
        #expect(try boards(for: 60, of: airport).last?.arrivals.map(\.runway) == [String(runway.dropFirst(4))])
        let neighbor = try #require(Atlas.bundled.airport(neighbor))
        #expect(try boards(for: 100, of: neighbor).allSatisfy(\.arrivals.isEmpty))
    }

    /// Returns an aircraft that takes off towards another airport.
    private func departure(
        _ callsign: ShortCode,
        from origin: ShortCode,
        towards other: ShortCode
    ) throws -> SimulatedAircraft {
        let origin = try #require(Atlas.bundled.airport(origin)?.coordinate)
        let heading = origin.bearing(to: try #require(Atlas.bundled.airport(other)?.coordinate))
        return SimulatedAircraft(
            address: AircraftAddress(rawValue: UInt32(callsign[3])),
            callsign: callsign,
            start: origin,
            heading: heading,
            groundSpeed: 200,
            altitude: 100,
            verticalRate: 1500
        )
    }

    @Test("shows a departure only at the airport where the aircraft has taken off, also when it is above another one")
    func distinguishesDepartures() throws {
        device.network.sky = SimulatedSky(aircraft: [
            try departure("DAL1", from: "LGA", towards: "JFK"), try departure("JBU2", from: "JFK", towards: "LGA"),
            try departure("UAL3", from: "EWR", towards: "TEB"),
        ])
        // After three minutes, they have flown 10 miles.
        for (code, name) in [("JFK", "JBU2"), ("LGA", "DAL1"), ("EWR", "UAL3")] as [(ShortCode, String)] {
            let airport = try #require(Atlas.bundled.airport(code))
            let boards = try boards(for: 60, of: airport)
            #expect(boards.last?.departures.map(\.track.name) == [name])
            #expect(boards.allSatisfy { $0.departures.allSatisfy { $0.track.name == name } })
        }
        let teterboro = try #require(Atlas.bundled.airport("TEB"))
        #expect(try boards(for: 60, of: teterboro).allSatisfy(\.departures.isEmpty))
    }

    @Test(
        "shows departures from runways that are far from the center of the airport or close to a seaplane base",
        arguments: [
            ("AMS 36L", 1.3), ("AMS 18R", 1.3), ("IST 09", 1.3), ("YEG 12", 1.3), ("YYJ 27", 1.3), ("YVR 13", 1.3),
            ("AUH 31L", 4.5), ("LGA 22", 5),
        ]
    )
    func showsDepartures(runway: String, distance: NauticalMiles) throws {
        device.network.sky = SimulatedSky(aircraft: [try .departing(runway, callsign: "KLM1", distance: distance)])
        let airport = try #require(Atlas.bundled.airport(ShortCode(String(runway.prefix(3)))))
        #expect(try boards(for: 60, of: airport).last?.departures.map(\.track.name) == ["KLM1"])
    }

    @Test("shows the departure of a light aircraft that was first seen above a heliport")
    func ignoresHeliports() throws {
        // Southeast of Torrance, there is one at the port of Los Angeles.
        var aircraft = try SimulatedAircraft.departing("TOA 11L", callsign: "N12345", distance: 4.7)
        (aircraft.type, aircraft.category, aircraft.groundSpeed) = ("C172", "A1", 80)
        device.network.sky = SimulatedSky(aircraft: [aircraft])
        let airport = try #require(Atlas.bundled.airport("TOA"))
        #expect(try boards(for: 60, of: airport).last?.departures.map(\.track.name) == ["N12345"])
    }

    @Test("does not take an aircraft for a departure that was first seen on its way to the airport")
    func ignoresArrivals() throws {
        device.network.sky = SimulatedSky(aircraft: [
            aircraft(
                "N12",
                at: LocalPoint(x: 0, y: 9),
                heading: 180,
                groundSpeed: 100,
                height: 1500,
                verticalRate: 600
            )
        ])
        #expect(try boards(for: 60).allSatisfy(\.departures.isEmpty))
    }

    @Test("leaves out a departure if it was first seen where it could have come from several airports")
    func leavesOutUncertainDepartures() throws {
        let laGuardia = try #require(Atlas.bundled.airport("LGA"))
        let start = LocalProjection(center: laGuardia.coordinate).coordinate(of: LocalPoint(x: 0, y: 3))
        var aircraft = try departure("DAL1", from: "LGA", towards: "JFK")
        (aircraft.start, aircraft.heading, aircraft.altitude) = (start, 0, 2500)
        device.network.sky = SimulatedSky(aircraft: [aircraft])
        #expect(try boards(for: 60, of: laGuardia).allSatisfy(\.departures.isEmpty))
        aircraft.altitude = 800
        aircraft.address = AircraftAddress(rawValue: 0xA00002)
        device.network.sky = SimulatedSky(aircraft: [aircraft])
        try device.advance(by: 540)
        #expect(try boards(for: 60, of: laGuardia).last?.departures.count == 1)
    }

    @Test("knows that an airliner cannot have departed from a short runway")
    func considersRunwayLength() throws {
        let chicago = try #require(Atlas.bundled.airport("ORD"))
        let airports = DepartureAirports(around: CoverageArea(center: chicago.coordinate, radius: 10))
        func origin(_ type: ShortCode, _ altitude: Feet) -> ShortCode? {
            // Above the airport of Schaumburg, six miles from the runways of O'Hare.
            let position = Coordinate(clampingLatitude: 41.99, longitude: -88.09)
            let report = PositionReport.test(at: position) {
                ($0.type, $0.altitude, $0.heading) = (type, .feet(altitude), 270)
            }
            return airports.origin(of: Track(report))?.code
        }
        #expect(origin("B738", 2300) == "ORD")
        #expect(origin("C172", 1200) == "K06C")
    }

    @Test("does not take an aircraft for a departure that flies past the airport without climbing")
    func ignoresLowAircraft() throws {
        device.network.sky = SimulatedSky(aircraft: [
            aircraft("N12", at: LocalPoint(x: 1, y: 1), heading: 45, groundSpeed: 100, height: 900)
        ])
        #expect(try boards(for: 60).allSatisfy(\.departures.isEmpty))
    }

    @Test("shows the next departure of an aircraft that has just landed")
    func showsNextFlight() throws {
        func fly(_ aircraft: SimulatedAircraft, for duration: Seconds) throws -> AirportBoard? {
            device.network.sky = SimulatedSky(aircraft: [aircraft])
            return try boards(for: duration).last
        }
        let approach = try SimulatedAircraft.approaching("DEN 16R", callsign: "UAL1")
        #expect(try fly(approach, for: 60)?.arrivals.count == 1)
        var parked = approach
        (parked.start, parked.groundSpeed, parked.isOnGround) = (airport.coordinate, 0, true)
        // The simulated aircraft return to their start every ten minutes.
        #expect(try fly(parked, for: 540)?.groundCount == 1)
        var departing = parked
        (departing.isOnGround, departing.groundSpeed) = (false, 180)
        (departing.altitude, departing.verticalRate) = (airport.elevation + 200, 1500)
        #expect(try fly(departing, for: 60)?.departures.count == 1)
    }

    @Test("lists the runway with the most arrivals first")
    func sortsRunways() throws {
        device.network.sky.aircraft = try ["16R", "17R", "17R"].enumerated().map { index, runway in
            var aircraft = try SimulatedAircraft.approaching("DEN \(runway)", callsign: ShortCode("UAL\(index)"))
            aircraft.address = AircraftAddress(rawValue: UInt32(index + 1))
            aircraft.altitude += Double(index) * 100
            return aircraft
        }
        #expect(try boards(for: 15).last?.landingRunways == ["17R", "16R"])
    }

    @Test(
        "asks for the weather every ten minutes, also at an airport without a weather station",
        arguments: [true, false]
    )
    func updatesWeather(hasStation: Bool) throws {
        if !hasStation { device.network.airportsWithoutWeather = ["KDEN"] }
        #expect(try (boards(for: 1190).last?.weather != nil) == hasStation)
        #expect(device.network.requests(to: .weather).count == 2)
        #expect(device.network.violations.isEmpty)
    }

    @Test("does not ask for the weather at a small airport without an international code")
    func respectsLocalCodes() throws {
        let field = try #require(Atlas.bundled.airport("89D"))
        #expect(try boards(for: 30, of: field).last?.weather == nil)
        #expect(device.network.requests(to: .weather).isEmpty)
    }

    @Test("says that the traffic is missing after the second failure in a row, until the servers respond again")
    func reportsOutage() throws {
        device.setPositionServers(.unreachable)
        var boards = try boards(for: 60)
        let firstFailure = try #require(boards.firstIndex { $0.coverage == .failing })
        #expect(boards[..<firstFailure].count > 2)
        #expect(boards.last?.coverage == .failing)
        device.setPositionServers(.normal)
        boards = try self.boards(for: 3)
        #expect(boards.last?.coverage == .complete, "Somebody is waiting for it, so there is no pause.")
    }

    @Test("shows the weather soon after an outage")
    func retriesWeather() throws {
        device.network[.weather] = .unreachable
        #expect(try #require(boards(for: 50).last).weather == nil)
        device.network[.weather] = .normal
        #expect(try #require(boards(for: 90).last).weather != nil)
    }

    @Test("sends no more requests when nobody looks at it any more")
    func stops() throws {
        #expect(try boards(for: 25).count > 4)
        let requestCount = device.positionRequestCount
        #expect(requestCount >= 2)
        try device.advance(by: 600)
        #expect(device.positionRequestCount == requestCount)
    }
}
