import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Sky over the user")
struct SkyDomeTests {
    /// Returns the middle of the aircraft in the drawing.
    ///
    /// - Parameter distance: Over the ground, in miles.
    private func place(toward azimuth: Degrees, distance: Double, altitude: Feet) throws -> CGPoint {
        let angle = azimuth * radiansPerDegree
        let point = LocalPoint(x: distance * sin(angle), y: distance * cos(angle))
        let dome = SkyDome(
            with: try #require(Atlas.bundled.aircraftType("B738")),
            at: SkyPosition(of: point, altitude, observerAltitude: 0),
            heading: 0,
            in: .highlight
        )
        let points = dome.drawing.shapes.filter { $0.color == .highlight }.flatMap(\.elements).compactMap(\.end)
        let (x, y) = (points.map(\.x), points.map(\.y))
        return CGPoint(
            x: (try #require(x.min()) + #require(x.max())) / 2,
            y: (try #require(y.min()) + #require(y.max())) / 2
        )
    }

    @Test("shows an aircraft in its direction, and closer to the middle the higher it is")
    func placesAircraft() throws {
        // At 45 degrees, half of the way to the edge.
        let east = try place(toward: 90, distance: 5, altitude: 5 * feetPerNauticalMile)
        #expect(abs(east.x - 97) < 2)
        #expect(abs(east.y - 70) < 2)
        let zenith = try place(toward: 200, distance: 0, altitude: 30_000)
        #expect(hypot(zenith.x - 70, zenith.y - 70) < 2)
        let (low, high) = (
            try place(toward: 0, distance: 20, altitude: 9000), try place(toward: 0, distance: 5, altitude: 9000)
        )
        #expect(low.y < high.y)
    }

    @Test("keeps an aircraft below the horizon at the edge")
    func clampsElevation() throws {
        #expect(try abs(place(toward: 90, distance: 250, altitude: 1000).x - 124) < 2)
    }
}
