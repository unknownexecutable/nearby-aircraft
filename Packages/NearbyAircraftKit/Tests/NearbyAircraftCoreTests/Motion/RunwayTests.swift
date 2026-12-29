import Testing

@testable import NearbyAircraftCore

@Suite("Runway")
struct RunwayTests {
    @Test("tells how far an aircraft is from the threshold and the centerline")
    func computesRelativePosition() {
        let runway = Runway(
            threshold: LocalPoint(x: 1, y: 2),
            heading: 90,
            length: 2,
            elevation: 0,
            airportRank: 0,
            hasScheduledService: true,
            name: "SFO 9"
        )
        let position = runway.relativePosition(of: LocalPoint(x: -4, y: 1.5), heading: 80)
        #expect(abs(position.distanceToThreshold - 5) < 1e-9)
        #expect(abs(position.lateralOffset - 0.5) < 1e-9, "South of an eastbound runway is to its right.")
        #expect(abs(position.headingError + 10) < 1e-9)
    }
}
