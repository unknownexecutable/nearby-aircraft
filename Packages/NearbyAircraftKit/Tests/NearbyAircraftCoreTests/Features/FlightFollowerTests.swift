import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Flight follower")
struct FlightFollowerTests {
    private let device: TestDevice

    init() throws { device = try TestDevice(sky: SimulatedSky(aircraft: [])) }

    private func aircraft(
        _ callsign: ShortCode,
        at start: Coordinate,
        heading: Degrees,
        groundSpeed: Knots,
        altitude: Feet
    ) -> SimulatedAircraft {
        SimulatedAircraft(
            address: .test,
            callsign: callsign,
            start: start,
            heading: heading,
            groundSpeed: groundSpeed,
            altitude: altitude,
            isOnGround: altitude == 0
        )
    }

    @discardableResult
    private func follow(_ text: String, _ core: AircraftCore) throws -> Bool {
        try device.simulation.run { try await core.follower.follow(text) }
    }

    @Test("predicts the landing of a flight anywhere in the world")
    func predictsLanding() throws {
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        let core = device.makeCore()
        try device.run(core) {
            #expect(try follow("united 1", core))
            try device.advance(by: 15)
            let flight = try #require(core.follower.flight.value)
            #expect(flight.status == .airborne)
            #expect(flight.name == "UAL1")
            let landing = try #require(flight.landing)
            #expect(landing.runway == "DEN 16R")
            #expect((120..<230).contains(landing.time - core.environment.clock.now))
        }
        #expect(device.network.violations.isEmpty)
    }

    @Test(
        "is found by the number on the ticket, whatever the airline is",
        arguments: [
            ("LX 8", "SWR8"), ("FR 1234", "RYR1234"), ("TK 0001", "THY1"), ("British Airways 286", "BAW286"),
            ("United flight 123", "UAL123"), ("easyJet 1234", "EJU1234"), ("YX 4512", "RPA4512"), ("n-172sp", "N172SP"),
            ("UA 5432", "GJS5432"),
        ]
    )
    func understandsTicketNumbers(text: String, callsign: ShortCode) throws {
        let start = Coordinate(clampingLatitude: 47, longitude: 8)
        device.network.sky.aircraft = [aircraft(callsign, at: start, heading: 90, groundSpeed: 400, altitude: 30_000)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            #expect(try follow(text, core))
            try device.advance(by: 15)
            let flight = try #require(core.follower.flight.value)
            #expect(flight.status == .airborne)
            #expect(flight.name == callsign.string)
        }
        #expect(device.network.violations.isEmpty)
    }

    @Test("is always the same aircraft if two use the same callsign", arguments: 1...5)
    func choosesSameAircraft(attempt: Int) throws {
        device.network.sky.aircraft = (1...4 as ClosedRange<UInt32>).map { number in
            let start = Coordinate(clampingLatitude: 40 + Double(number), longitude: -100)
            var aircraft = aircraft("UAL1", at: start, heading: 90, groundSpeed: 400, altitude: 30_000)
            aircraft.address = AircraftAddress(rawValue: number)
            return aircraft
        }
        let core = device.makeCore()
        try device.run(core) {
            #expect(try follow("UAL1", core))
            try device.advance(by: 15)
            #expect(core.follower.flight.value?.track?.address.rawValue == 1)
        }
    }

    @Test("is not mistaken for that of another airline with the same partner")
    func ignoresAmbiguousFlights() throws {
        let start = Coordinate(clampingLatitude: 47, longitude: -122)
        device.network.sky.aircraft = [aircraft("SKW3456", at: start, heading: 90, groundSpeed: 400, altitude: 30_000)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            #expect(try follow("UA 3456", core))
            try device.advance(by: 60)
            #expect(core.follower.flight.value?.status == .notReceived)
            #expect(core.follower.flight.value?.name == "UAL3456")
        }
    }

    @Test("is found with a single request, whichever of the possible callsigns it has")
    func asksOnlyAsNecessary() throws {
        let start = Coordinate(clampingLatitude: 47, longitude: 8)
        device.network.sky.aircraft = [aircraft("EZY1234", at: start, heading: 90, groundSpeed: 400, altitude: 30_000)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("U2 1234", core)
            try device.advance(by: 15)
            #expect(core.follower.flight.value?.name == "EZY1234")
        }
        #expect(device.network.requests.count { $0.area == nil && $0.server != .routes } == 1)
    }

    @Test("ends some minutes after the landing, also at an airport without a receiver", arguments: [true, false])
    func endsAfterLanding(isReceivedOnGround: Bool) throws {
        let denver = try #require(Atlas.bundled.airport("DEN"))
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 200)
            #expect(core.follower.flight.value?.status == .airborne)

            let parked = aircraft("UAL1", at: denver.coordinate, heading: 0, groundSpeed: 0, altitude: 0)
            device.network.sky.aircraft = isReceivedOnGround ? [parked] : []
            try device.advance(by: 480)
            #expect(core.follower.flight.value?.status == (isReceivedOnGround ? .onGround : .notReceived))
            let landing = try #require(core.follower.flight.value?.landing)
            #expect(landing.runway == "DEN 16R")
            #expect(landing.time < core.environment.clock.now - 300)
            try device.advance(by: 480)
            #expect(core.follower.flight.value?.status == .landed)

            let requestCount = device.positionRequestCount
            device.network.sky.aircraft = [
                aircraft("UAL2", at: denver.coordinate, heading: 0, groundSpeed: 300, altitude: 15_000)
            ]
            try device.advance(by: 600)
            #expect(core.follower.flight.value?.status == .landed)
            #expect(device.positionRequestCount == requestCount)
        }
    }

    @Test("has landed as soon as the aircraft is on the ground, even if that is earlier than predicted")
    func correctsLandingTime() throws {
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        let denver = try #require(Atlas.bundled.airport("DEN"))
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 120)
            #expect(try #require(core.follower.flight.value?.landing).time > core.environment.clock.now + 30)
            device.network.sky.aircraft = [
                aircraft("UAL1", at: denver.coordinate, heading: 0, groundSpeed: 0, altitude: 0)
            ]
            try device.advance(by: 20)
            #expect(try #require(core.follower.flight.value?.landing).time <= core.environment.clock.now)
        }
    }

    @Test("still shows where the flight has landed if nobody receives the aircraft on the ground")
    func remembersLanding() throws {
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 190)
            device.network.sky.aircraft = []
            try device.advance(by: 60)
            let landing = try #require(core.follower.flight.value?.landing)
            #expect(landing.runway == "DEN 16R")
            #expect(landing.time < core.environment.clock.now)
            #expect(core.follower.flight.value?.scene?.flights.isEmpty == true)
        }
    }

    @Test("ends some minutes after the aircraft has come down where there is no runway")
    func endsAwayFromAirports() throws {
        // In the desert of Nevada.
        let place = Coordinate(clampingLatitude: 38.4, longitude: -115.9)
        func helicopter(altitude: Feet) -> SimulatedAircraft {
            aircraft("N911LF", at: place, heading: 0, groundSpeed: 0, altitude: altitude)
        }
        device.network.sky.aircraft = [helicopter(altitude: 7000)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("N911LF", core)
            try device.advance(by: 60)
            #expect(core.follower.flight.value?.status == .airborne)
            device.network.sky.aircraft = [helicopter(altitude: 0)]
            try device.advance(by: 300)
            #expect(core.follower.flight.value?.status == .onGround)
            #expect(core.follower.flight.value?.landing == nil)
            try device.advance(by: 400)
            #expect(core.follower.flight.value?.status == .landed)
        }
    }

    @Test("knows the runway while the aircraft floats above it, rolls to the gate and turns its transponder off")
    func followsRealLanding() throws {
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        // Half a mile behind the threshold, still in the air.
        var floating = try SimulatedAircraft.departing("DEN 16R", callsign: "UAL1", distance: 0.5)
        (floating.groundSpeed, floating.verticalRate) = (130, -200)
        var parked = floating
        (parked.isOnGround, parked.groundSpeed) = (true, 0)

        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 205)
            for (aircraft, duration) in [([floating], 20), ([parked], 300), ([], 200)]
                as [([SimulatedAircraft], Seconds)]
            {
                device.network.sky.aircraft = aircraft
                try device.advance(by: duration)
                #expect(core.follower.flight.value?.landing?.runway == "DEN 16R")
                #expect(try #require(core.follower.flight.value?.landing).time < core.environment.clock.now)
            }
            #expect(core.follower.flight.value?.status == .notReceived)
            try device.advance(by: 700)
            #expect(core.follower.flight.value?.status == .landed)
        }
    }

    @Test("is not taken for landed if it goes around")
    func recognizesGoAround() throws {
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 205)
            #expect(core.follower.flight.value?.landing != nil)
            device.network.sky.aircraft = [try .departing("DEN 16R", callsign: "UAL1", distance: 1.5)]
            try device.advance(by: 20)
            let flight = try #require(core.follower.flight.value)
            #expect(flight.landing == nil)
            #expect(flight.status == .airborne)
        }
    }

    /// Follows a flight from San Francisco to Chicago over Utah for a minute, in a process that iOS then terminates. It will take
    /// about two and a half more hours.
    private func followFlightToChicago() throws {
        device.network.routes = ["UAL1": ["KSFO", "KORD"]]
        let start = Coordinate(clampingLatitude: 40, longitude: -112)
        device.network.sky.aircraft = [aircraft("UAL1", at: start, heading: 80, groundSpeed: 450, altitude: 35_000)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 60)
            #expect(core.follower.flight.value?.status == .airborne)
        }
        device.network.sky.aircraft = []
    }

    @Test("has presumably landed when it must have arrived, even if nobody has received it since the cruise")
    func landsUnnoticed() throws {
        try followFlightToChicago()
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try device.advance(by: 3 * 3600)
            #expect(core.follower.flight.value?.status == .notReceived, "It can be late.")
            try device.advance(by: 3600)
            #expect(core.follower.flight.value?.status == .presumablyLanded)
        }
    }

    @Test("is still followed if it arrives much later than expected")
    func toleratesDelay() throws {
        try followFlightToChicago()
        try device.advance(by: 5 * 3600)
        let chicago = Coordinate(clampingLatitude: 41.5, longitude: -90)
        device.network.sky.aircraft = [aircraft("UAL1", at: chicago, heading: 80, groundSpeed: 400, altitude: 20_000)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try device.advance(by: 60)
            #expect(core.follower.flight.value?.status == .airborne)
            device.network.sky.aircraft = []
            try device.advance(by: 1200)
            #expect(core.follower.flight.value?.status == .notReceived)
        }
    }

    @Test("waits at the gate until the departure")
    func waitsForDeparture() throws {
        let seattle = Coordinate(clampingLatitude: 47.45, longitude: -122.31)
        device.network.sky.aircraft = [aircraft("ASA9", at: seattle, heading: 180, groundSpeed: 0, altitude: 0)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("AS9", core)
            try device.advance(by: 3600)
            #expect(core.follower.flight.value?.status == .onGround)
            device.network.sky.aircraft[0].isOnGround = false
            device.network.sky.aircraft[0].altitude = 5000
            try device.advance(by: 30)
            #expect(core.follower.flight.value?.status == .airborne)
        }
    }

    @Test("does not confuse the flight with another one of the same aircraft, or with the same one on the next day")
    func distinguishesFlights() throws {
        let start = Coordinate(clampingLatitude: 40, longitude: -100)
        var flight = aircraft("UAL1", at: start, heading: 90, groundSpeed: 400, altitude: 30_000)
        device.network.sky.aircraft = [flight]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 30)
            #expect(core.follower.flight.value?.status == .airborne)

            flight.callsign = "UAL2"
            device.network.sky.aircraft = [flight]
            try device.advance(by: 600)
            #expect(core.follower.flight.value?.status == .notReceived)

            flight.callsign = "UAL1"
            flight.address = AircraftAddress(rawValue: 0xAB1234)
            device.network.sky.aircraft = [flight]
            try device.advance(by: 600)
            #expect(core.follower.flight.value?.status == .notReceived)
        }
    }

    @Test("accepts another aircraft for the flight before the departure")
    func changesAircraft() throws {
        let seattle = Coordinate(clampingLatitude: 47.45, longitude: -122.31)
        var flight = aircraft("ASA9", at: seattle, heading: 180, groundSpeed: 0, altitude: 0)
        device.network.sky.aircraft = [flight]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("ASA9", core)
            try device.advance(by: 30)
            flight.address = AircraftAddress(rawValue: 0xAB1234)
            device.network.sky.aircraft = [flight]
            try device.advance(by: 600)
            #expect(core.follower.flight.value?.status == .onGround)
            #expect(core.follower.flight.value?.track?.address == flight.address)
        }
    }

    @Test("finds an aircraft again that sends neither a callsign nor a registration")
    func followsAddress() throws {
        let start = Coordinate(clampingLatitude: 40, longitude: -100)
        device.network.sky.aircraft = [aircraft("", at: start, heading: 90, groundSpeed: 400, altitude: 30_000)]
        let track = Track(.test { ($0.callsign, $0.registration, $0.altitude) = (.empty, .empty, .feet(30_000)) })
        let first = device.makeCore(location: .denied)
        try device.simulation.run { try await first.follower.follow(track) }
        #expect(first.follower.flight.value?.status == .airborne)

        let second = device.makeCore(location: .denied)
        try device.run(second) {
            try device.advance(by: 20)
            let flight = try #require(second.follower.flight.value)
            #expect(flight.status == .airborne)
            #expect(flight.name == track.name)
            #expect(flight.track?.address == .test)
        }
    }

    @Test("gives up a flight that has not been found for a day and a half")
    func givesUp() throws {
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("ZZZ999", core)
            try device.advance(by: 35 * 3600)
            #expect(core.follower.flight.value?.status == .notReceived)
            try device.advance(by: 3600 + 300)
            #expect(core.follower.flight.value == nil)
        }
    }

    @Test("is found at once even if only the server with the quota knows it, and has already used its share of the day")
    func findsFlightAtOnce() throws {
        let start = Coordinate(clampingLatitude: 40, longitude: -100)
        device.network.sky.aircraft = [aircraft("UAL1", at: start, heading: 90, groundSpeed: 400, altitude: 30_000)]
        device.network[.adsbFi] = .emptyLists
        // It is 8 p.m. in UTC, so five sixths of the quota may have been used.
        device.network.otherClientsRequestCount = SimulatedNetwork.dailyQuota * 9 / 10
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 20)
            try follow("UAL1", core)
            try device.advance(by: 5)
            #expect(core.follower.flight.value?.status == .airborne)
        }
        #expect(device.network.violations.isEmpty)
    }

    @Test("asks the server with the quota for all possible callsigns at once")
    func savesQuota() throws {
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UA 5432", core)
            try device.advance(by: 30)
            #expect(core.follower.flight.value?.status == .notReceived)
            let start = core.environment.clock.date
            try device.advance(by: 1800)
            let requests = device.network.requests.filter { $0.date > start }
            #expect(requests.count { $0.server == .adsbFi } == 28, "All four, seven times")
            #expect(requests.count { $0.server == .adsbLol } == 7)
        }
    }

    @Test("shows the traffic ahead of the flight")
    func looksAhead() throws {
        let start = Coordinate(clampingLatitude: 40, longitude: -100)
        device.network.sky.aircraft = [aircraft("UAL1", at: start, heading: 90, groundSpeed: 480, altitude: 30_000)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 30)
            let flight = try #require(core.follower.flight.value)
            let scene = try #require(flight.scene)
            let position = try #require(flight.track).position(at: scene.timestamp)
            #expect(abs(position.bearing(to: scene.area.center) - 90) < 1)
            #expect(abs(position.distance(to: scene.area.center) - 20) < 1)
        }
    }

    @Test("asks the servers less and less often while nobody receives the flight")
    func backsOff() throws {
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("BAW286", core)
            try device.advance(by: 20)
            #expect(core.follower.flight.value?.status == .notReceived)
            let requestCounts = try (0..<3).map { _ in
                let previousCount = device.positionRequestCount
                try device.advance(by: 600)
                return device.positionRequestCount - previousCount
            }
            #expect(requestCounts[0] > requestCounts[1])
            #expect((1...6).contains(requestCounts[2]))

            let atlantic = Coordinate(clampingLatitude: 51.5, longitude: -20)
            device.network.sky.aircraft = [
                aircraft("BAW286", at: atlantic, heading: 280, groundSpeed: 480, altitude: 36_000)
            ]
            try device.advance(by: 330)
            #expect(core.follower.flight.value?.status == .airborne)

            device.network.sky.aircraft = []
            try device.advance(by: 150)
            let flight = try #require(core.follower.flight.value)
            #expect(flight.status == .notReceived)
            #expect(flight.track?.callsign == "BAW286", "The last known position remains available.")
        }
        #expect(device.network.violations.isEmpty)
    }

    @Test(
        "tells a flight that nobody receives from a lost connection, and finds it as soon as the device is online again"
    )
    func reportsLostConnection() throws {
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        device.setPositionServers(.unreachable)
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 100)
            #expect(core.follower.flight.value?.status == .noConnection)
            device.setPositionServers(.normal)
            try device.simulation.run { await core.deviceDidConnect() }
            try device.advance(by: 3)
            #expect(core.follower.flight.value?.status == .airborne)
        }
    }

    @Test("does not take a flight for landed while there is no connection")
    func waitsForConnection() throws {
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("UAL1", core)
            try device.advance(by: 100)
            #expect(core.follower.flight.value?.landing != nil)
            device.setPositionServers(.unreachable)
            try device.advance(by: 1200)
            #expect(core.follower.flight.value?.status == .noConnection)
            device.setPositionServers(.normal)
            device.network.sky.aircraft = []
            try device.advance(by: 100)
            #expect(core.follower.flight.value?.status == .landed)
        }
    }

    @Test("continues with the flight of the last launch as soon as the database is available")
    func survivesLockedPhone() throws {
        device.network.sky.aircraft = [try .approaching("DEN 16R", callsign: "UAL1")]
        try follow("UAL1", device.makeCore())
        try device.folder.setAvailable(false)
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try device.advance(by: 20)
            #expect(core.follower.flight.value == nil)
            #expect(device.errors.value.contains { $0.hasPrefix("The followed flight cannot be loaded") })
            try device.folder.setAvailable(true)
            try device.advance(by: 40)
            #expect(core.follower.flight.value?.status == .airborne)
        }
    }

    @Test("continues after a restart of the app, until the user stops it")
    func survivesRestart() throws {
        let seattle = Coordinate(clampingLatitude: 47.45, longitude: -122.31)
        device.network.sky.aircraft = [aircraft("ASA9", at: seattle, heading: 180, groundSpeed: 0, altitude: 0)]
        try follow("AS9", device.makeCore())

        let second = device.makeCore()
        try device.run(second) {
            try device.advance(by: 20)
            #expect(second.follower.flight.value?.status == .onGround)
            #expect(second.follower.flight.value?.name == "ASA9")
            try device.simulation.run { try await second.follower.stop() }
            #expect(second.follower.flight.value == nil)
        }
        let third = device.makeCore()
        try device.run(third) { try device.advance(by: 20) }
        #expect(third.follower.flight.value == nil)
    }

    @Test("changes to another flight at once")
    func changesFlight() throws {
        let start = Coordinate(clampingLatitude: 40, longitude: -100)
        device.network.sky.aircraft = [aircraft("UAL1", at: start, heading: 90, groundSpeed: 400, altitude: 30_000)]
        let core = device.makeCore(location: .denied)
        try device.run(core) {
            try follow("ZZZ999", core)
            try device.advance(by: 100)
            #expect(core.follower.flight.value?.status == .notReceived)
            try follow("UA1", core)
            try device.advance(by: 3)
            #expect(core.follower.flight.value?.status == .airborne)
        }
    }

    @Test(
        "rejects a text that is not a flight",
        arguments: ["", "   ", "a flight to Paris", "BA 286 to London", "flight 286"]
    )
    func rejectsText(text: String) throws {
        let core = device.makeCore()
        #expect(try !follow(text, core))
        #expect(core.follower.flight.value == nil)
    }
}
