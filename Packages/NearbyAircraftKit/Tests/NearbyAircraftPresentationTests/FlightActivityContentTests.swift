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
        #expect(FlightActivityContent(flight, nil, clock) == nil)

        flight.track = Track(.test { ($0.callsign, $0.type) = ("UAL1", "B738") })
        flight.status = .airborne
        let content = try #require(FlightActivityContent(flight, nil, clock))
        #expect(content.name == "UAL1")
        #expect(content.type == "B738")
        #expect(content.status == .airborne)
        #expect(content.altitude == .feet(10_000))
        #expect(content.groundSpeed == 400)
        #expect(content.landing == nil)

        let track = try #require(flight.track)
        flight.landing = PredictedLanding(track: track, runway: "SFO 28R", time: clock.now + 120)
        let landingContent = try #require(FlightActivityContent(flight, nil, clock)?.landing)
        #expect(landingContent.runway == "SFO 28R")
        #expect(abs(landingContent.date.timeIntervalSince(clock.date) - 120) < 0.001)

        #expect(content.nextDate(after: clock.date) == nil)
        let view = UpcomingView(
            track: track,
            time: clock.now + 60,
            position: SkyPosition(of: LocalPoint(x: -9, y: 9), 12_000, observerAltitude: 0)
        )
        let viewContent = try #require(FlightActivityContent(flight, view, clock))
        #expect(viewContent.appearance?.azimuth == -45)
        #expect(viewContent.appearance?.elevation == view.position.elevation)
        // Then, the picture shows where the user has to look.
        #expect(viewContent.picture?.size == SkyDome.size)
        #expect(content.picture?.size == AircraftPortrait.size)
        #expect(viewContent.nextDate(after: clock.date) == viewContent.appearance?.date)
        #expect(viewContent.nextDate(after: clock.date + 90) == viewContent.landing?.date)
        #expect(viewContent.nextDate(after: clock.date + 150) == nil)

        flight.track = Track(.test { ($0.altitude, $0.type) = (.unknown, "") })
        let unknown = try #require(FlightActivityContent(flight, nil, clock))
        #expect(unknown.altitude == .unknown)
        #expect(unknown.picture == nil)
        #expect(unknown.symbol == nil)
        // iOS accepts up to 4 KB.
        #expect(try JSONEncoder().encode(viewContent).count < 500)
    }
}
