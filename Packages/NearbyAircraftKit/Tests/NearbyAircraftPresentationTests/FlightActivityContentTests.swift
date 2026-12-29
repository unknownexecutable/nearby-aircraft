import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Live Activity of a flight")
struct FlightActivityContentTests {
    private let clock = CoreClock(SimulatedClock(start: Date(timeIntervalSince1970: 1_798_286_400)))

    @Test("shows the values of the flight, and does not exist before the flight has been found")
    func showsFlight() throws {
        var flight = FollowedFlight(name: "UAL1", startDate: clock.date)
        #expect(FlightActivityContent(flight, clock: clock) == nil)

        flight.track = Track(.test { ($0.callsign, $0.type) = ("UAL1", "B738") })
        flight.status = .airborne
        let content = try #require(FlightActivityContent(flight, clock: clock))
        #expect(content.name == "UAL1")
        #expect(content.type == "B738")
        #expect(content.status == .airborne)
        #expect(content.altitude == .feet(10_000))
        #expect(content.groundSpeed == 400)
        #expect(content.landing == nil)

        let track = try #require(flight.track)
        flight.landing = PredictedLanding(track: track, runway: "SFO 28R", time: clock.now + 120)
        let landingContent = try #require(FlightActivityContent(flight, clock: clock)?.landing)
        #expect(landingContent.runway == "SFO 28R")
        #expect(abs(landingContent.date.timeIntervalSince(clock.date) - 120) < 0.001)

        flight.track = Track(.test { $0.altitude = .unknown })
        #expect(FlightActivityContent(flight, clock: clock)?.altitude == .unknown)
        // iOS accepts up to 4 KB.
        #expect(try JSONEncoder().encode(content).count < 500)
    }
}
