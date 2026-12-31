import Foundation
import NearbyAircraftCore

/// The sky behind the sight in the colors of this minute, as long as no camera shows the real one.
public struct SightSky: Sendable {
    public struct Stop: Sendable {
        /// Red, green and blue in sRGB.
        public let color: SIMD3<Double>
        /// From 0 at the start to 1 at the end.
        public let location: Double
    }

    /// The points on the screen between which the colors change, from the ground to the zenith.
    public let start: CGPoint
    public let end: CGPoint
    public let stops: [Stop]

    /// Bright enough for the mood, and dark enough for the drawing in front of it.
    private static let brightness = 0.5

    init(in projection: SightProjection, sunElevation: Degrees) {
        let light = SkyLight(sunElevation: sunElevation)
        let azimuth = projection.azimuthOfCenter ?? 0
        // All of these points are on a line through the middle of the screen.
        let points = stride(from: -60.0, through: 90, by: 3).compactMap { elevation in
            projection.point(toward: SIMD3(azimuth: azimuth, elevation: elevation)).map { (elevation, point: $0) }
        }
        guard let first = points.first, let last = points.last, projection.azimuthOfCenter != nil else {
            // The user looks straight up or down.
            (start, end) = (.zero, CGPoint(x: 0, y: projection.size.height))
            stops = [Stop(color: Self.color(at: projection.isBelowHorizon ? -90 : 90, in: light), location: 0)]
            return
        }
        (start, end) = (first.point, last.point)
        let length = hypot(end.x - start.x, end.y - start.y)
        stops = points.flatMap { elevation, point in
            let location = hypot(point.x - first.point.x, point.y - first.point.y) / length
            let stop = Stop(color: Self.color(at: elevation, in: light), location: location)
            // The horizon is a sharp edge.
            return elevation == 0 ? [Stop(color: Self.color(at: -0.1, in: light), location: location), stop] : [stop]
        }
    }

    private static func color(at elevation: Degrees, in light: SkyLight) -> SIMD3<Double> {
        let ground = LineDrawing.Color.background.components
        if elevation < 0 { return ground + 0.1 * light.horizon * exp(elevation / 12) }
        let color =
            elevation < 14
            ? light.horizon + (light.middle - light.horizon) * (elevation / 14)
            : light.middle + (light.zenith - light.middle) * min(1, (elevation - 14) / 36)
        return color * brightness
    }
}

extension SightSnapshot {
    /// Returns `nil` in front of the picture of the camera, or while it is not known where the user is.
    public func sky(on screen: CGSize) -> SightSky? {
        guard !isOnPicture, let location = scene?.area.center else { return nil }
        return SightSky(
            in: SightProjection(attitude, size: screen, fieldOfView: fieldOfView),
            sunElevation: CelestialBody.sun.position(from: location, at: date).elevation
        )
    }
}
