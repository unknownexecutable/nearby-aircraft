import Foundation

/// A point in a plane, in nautical miles east and north of a center.
public struct LocalPoint: Sendable, Hashable {
    public var x: NauticalMiles
    public var y: NauticalMiles

    package init(x: NauticalMiles, y: NauticalMiles) {
        self.x = x
        self.y = y
    }

    public var distance: NauticalMiles { hypot(x, y) }

    func distance(to other: LocalPoint) -> NauticalMiles { hypot(other.x - x, other.y - y) }

    /// From -180 to 180.
    public var bearing: Degrees { atan2(x, y) / radiansPerDegree }
}

/// An equirectangular projection of the surroundings of a location.
///
/// It is cheap, and in middle latitudes the error of a distance is about one percent 100 miles from the center.
public struct LocalProjection: Sendable, Hashable {
    public let center: Coordinate
    let milesPerDegreeOfLongitude: Double

    package init(center: Coordinate) {
        self.center = center
        milesPerDegreeOfLongitude = 60 * cos(center.latitude * radiansPerDegree)
    }

    public func point(of coordinate: Coordinate) -> LocalPoint {
        LocalPoint(
            x: signedDegrees(coordinate.longitude - center.longitude) * milesPerDegreeOfLongitude,
            y: (coordinate.latitude - center.latitude) * 60
        )
    }

    /// How long a nautical mile to the east is in the plane at another latitude than that of the center.
    ///
    /// Without this factor, an aircraft 60 miles north of San Francisco would fly 1.4 % too slowly to the east.
    func eastScale(at latitude: Degrees) -> Double {
        let ratio = cos(center.latitude * radiansPerDegree) / cos(latitude * radiansPerDegree)
        // Close to a pole it is meaningless.
        return ratio.isFinite ? ratio.clamped(to: 0.5...2) : 1
    }

    public func coordinate(of point: LocalPoint) -> Coordinate {
        Coordinate(
            clampingLatitude: center.latitude + point.y / 60,
            // At the poles a degree of longitude has no length.
            longitude: center.longitude + point.x / max(milesPerDegreeOfLongitude, 1e-6)
        )
    }
}
