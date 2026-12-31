import Foundation
import NearbyAircraftCore
import Testing

@testable import NearbyAircraftPresentation

@Suite("Sky over the user")
struct SkyDomeTests {
    /// Returns the middle of the aircraft in the drawing.
    private func place(azimuth: Degrees, elevation: Degrees) throws -> CGPoint {
        let type = try #require(Atlas.bundled.aircraftType("B738"))
        let dome = SkyDome(with: type, azimuth: azimuth, elevation: elevation, heading: 0, in: .highlight)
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
        let east = try place(azimuth: 90, elevation: 45)
        #expect(abs(east.x - 97) < 2)
        #expect(abs(east.y - 70) < 2)
        let zenith = try place(azimuth: 200, elevation: 90)
        #expect(hypot(zenith.x - 70, zenith.y - 70) < 2)
        let (low, high) = (try place(azimuth: 0, elevation: 10), try place(azimuth: 0, elevation: 40))
        #expect(low.y < high.y)
    }

    @Test("keeps an aircraft below the horizon at the edge")
    func clampsElevation() throws {
        #expect(try abs(place(azimuth: 90, elevation: -5).x - 124) < 2)
    }
}
