import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Flight route")
struct FlightRouteTests {
    private func route(_ codes: ShortCode...) throws -> FlightRoute {
        let airports = codes.compactMap { Atlas.bundled.airport($0) }
        return try #require(FlightRoute(airports))
    }

    private func leg(
        of route: FlightRoute,
        at position: Coordinate,
        heading: Degrees,
        _ change: (inout PositionReport) -> Void = { _ in }
    ) -> FlightRoute.Leg? {
        var report = PositionReport.test(at: position) {
            $0.type = "B738"
            $0.altitude = .feet(34_000)
            $0.groundSpeed = 450
            $0.heading = heading
        }
        change(&report)
        return route.currentLeg(of: Track(report), at: .zero)
    }

    private let fresno = Coordinate(clampingLatitude: 36.7, longitude: -119.8)
    private let tucson = Coordinate(clampingLatitude: 33.5, longitude: -110)

    @Test("has a current leg that follows from the position and the heading")
    func findsLeg() throws {
        let route = try route("LGB", "OAK", "AUS")
        let first = try #require(leg(of: route, at: fresno, heading: 320))
        #expect(first.origin.iata == "LGB")
        #expect(first.destination.iata == "OAK")
        #expect((0.5...0.75).contains(first.progress))

        let second = try #require(leg(of: route, at: tucson, heading: 100))
        #expect(second.origin.iata == "OAK")
        #expect(second.destination.iata == "AUS")
        #expect(abs(try #require(second.arrivalTime).seconds / 60 - 85) < 25)
    }

    @Test(
        "expects that an aircraft becomes faster while it is still climbing",
        arguments: [("B738", 440, 270), ("DH8D", 280, 220)] as [(ShortCode, Knots, Knots)]
    )
    func estimatesTime(type: ShortCode, cruiseSpeed: Knots, approachSpeed: Knots) throws {
        let route = try route("SFO", "DEN")
        let nevada = Coordinate(clampingLatitude: 38.5, longitude: -118)
        func remainingTime(verticalRate: FeetPerMinute) throws -> Seconds {
            let leg = leg(of: route, at: nevada, heading: 80) {
                $0.type = type
                $0.altitude = .feet(12_000)
                $0.groundSpeed = 250
                $0.verticalRate = verticalRate
            }
            let expectedLeg = try #require(leg)
            let approach = 100 / min(approachSpeed, verticalRate > 0 ? cruiseSpeed : 250)
            let speed = verticalRate > 0 ? cruiseSpeed : 250
            let expected = ((expectedLeg.remainingDistance - 100) / speed + approach) * 3600
            #expect(try abs(#require(expectedLeg.arrivalTime).seconds - expected) < 1)
            return expected
        }
        #expect(try remainingTime(verticalRate: 2000) < remainingTime(verticalRate: 0))
    }

    @Test("needs the heading to tell the way there from the way back on a round trip")
    func usesHeading() throws {
        let route = try route("PHX", "HNL", "PHX")
        let ocean = Coordinate(clampingLatitude: 30, longitude: -138)
        #expect(leg(of: route, at: ocean, heading: 260)?.destination.iata == "HNL")
        #expect(leg(of: route, at: ocean, heading: 75)?.destination.iata == "PHX")
    }

    @Test(
        "is also accepted if the flight avoids Russia",
        arguments: [
            // Over the Arctic Ocean and Alaska, or south of the Black Sea.
            (72, -150, 230), (78, -60, 330), (41.5, 36, 90), (38, 110, 80),
        ] as [(Degrees, Degrees, Degrees)]
    )
    func acceptsDetours(latitude: Degrees, longitude: Degrees, heading: Degrees) throws {
        let position = Coordinate(clampingLatitude: latitude, longitude: longitude)
        #expect(leg(of: try route("LHR", "HND"), at: position, heading: heading) != nil)
        #expect(leg(of: try route("HND", "LHR"), at: position, heading: heading) == nil)
    }

    @Test("is rejected if the aircraft is far away or flies in the wrong direction")
    func rejectsImplausibleRoute() throws {
        let route = try route("LGB", "OAK", "AUS")
        #expect(leg(of: route, at: Coordinate(clampingLatitude: 40, longitude: -50), heading: 90) == nil)
        #expect(leg(of: route, at: tucson, heading: 280) == nil)
    }

    @Test("has no arrival time while the aircraft is on the ground")
    func handlesGround() throws {
        let route = try route("LGB", "OAK", "AUS")
        let first = try #require(leg(of: route, at: route.stops[0].coordinate, heading: 90) { $0.altitude = .ground })
        #expect(first.destination.iata == "OAK")
        #expect(first.arrivalTime == nil)
    }

    @Test("has at least two stops")
    func requiresStops() throws {
        #expect(FlightRoute([try #require(Atlas.bundled.airport("PHX"))]) == nil)
    }
}
