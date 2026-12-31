import Foundation
import NearbyAircraftCore
import Testing

@testable import NearbyAircraftPresentation

@Suite("Sky behind the sight")
struct SightSkyTests {
    private static let screen = CGSize(width: 440, height: 956)

    private func sky(elevation: Degrees, sunElevation: Degrees = 30) -> (sky: SightSky, projection: SightProjection) {
        let attitude = DeviceAttitude(azimuth: 120, elevation: elevation)
        let projection = SightProjection(attitude, size: Self.screen, fieldOfView: 32)
        return (SightSky(in: projection, sunElevation: sunElevation), projection)
    }

    @Test("begins at the horizon", arguments: [0, 15, 40] as [Degrees])
    func findsHorizon(elevation: Degrees) throws {
        let (sky, projection) = sky(elevation: elevation)
        let horizon = try #require(projection.point(toward: SIMD3(azimuth: 120, elevation: 0)))
        // The only place with two colors
        let edge = try #require(zip(sky.stops, sky.stops.dropFirst()).first { $0.location == $1.location })
        let y = sky.start.y + (sky.end.y - sky.start.y) * edge.0.location
        #expect(abs(y - horizon.y) < 0.5)
        #expect(edge.0.color.sum() < 0.3 * edge.1.color.sum())
    }

    @Test("has its stops in order, wherever the user looks", arguments: [-80, -30, 0, 45, 80, 90] as [Degrees])
    func sortsStops(elevation: Degrees) {
        let locations = sky(elevation: elevation).sky.stops.map(\.location)
        #expect(!locations.isEmpty)
        #expect(locations == locations.sorted())
        #expect(locations.allSatisfy { (0...1.0001).contains($0) })
    }

    @Test("is dark when the user looks straight down, and blue when they look straight up")
    func knowsUpFromDown() throws {
        let (up, down) = (
            try #require(sky(elevation: 90).sky.stops.last), try #require(sky(elevation: -90).sky.stops.last)
        )
        #expect(up.color.z > 1.5 * up.color.x)
        #expect(down.color.sum() < 0.3 * up.color.sum())
    }

    @Test("is blue by day, glows at the horizon in the evening, and is dark at night")
    func changesColors() throws {
        func horizon(_ sunElevation: Degrees) throws -> SIMD3<Double> {
            let stops = sky(elevation: 10, sunElevation: sunElevation).sky.stops
            return try #require(zip(stops, stops.dropFirst()).first { $0.location == $1.location }).1.color
        }
        let (day, evening, night) = (try horizon(40), try horizon(-4), try horizon(-20))
        #expect(day.z > 1.5 * day.x)
        #expect(evening.x > 2 * evening.z)
        #expect(night.sum() < 0.15)
    }
}
