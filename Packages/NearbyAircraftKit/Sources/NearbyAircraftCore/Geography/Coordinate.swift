import Foundation

/// A location. Both numbers are always in range.
public struct Coordinate: Sendable, Hashable, Codable {
    public let latitude: Degrees
    public let longitude: Degrees

    public init?(latitude: Degrees, longitude: Degrees) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.init(clampingLatitude: latitude, longitude: longitude)
    }

    /// Clamps the latitude at the poles and wraps the longitude around.
    package init(clampingLatitude latitude: Degrees, longitude: Degrees) {
        self.latitude = latitude.clamped(to: -90...90)
        // Wrapping would turn 180 into -180.
        self.longitude = (-180...180).contains(longitude) ? longitude : signedDegrees(longitude)
    }

    private enum CodingKeys: CodingKey { case latitude, longitude }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let latitude = try container.decode(Degrees.self, forKey: .latitude)
        let longitude = try container.decode(Degrees.self, forKey: .longitude)
        guard let coordinate = Coordinate(latitude: latitude, longitude: longitude) else {
            throw DecodingError.dataCorruptedError(forKey: .latitude, in: container, debugDescription: "Not on Earth.")
        }
        self = coordinate
    }

    public func distance(to other: Coordinate) -> NauticalMiles {
        let a = latitude * radiansPerDegree
        let b = other.latitude * radiansPerDegree
        let longitudeDifference = (other.longitude - longitude) * radiansPerDegree
        // Vincenty's formula for a sphere. Unlike the haversine and the law of cosines, it is accurate at any distance.
        let across = cos(b) * sin(longitudeDifference)
        let ahead = cos(a) * sin(b) - sin(a) * cos(b) * cos(longitudeDifference)
        let along = sin(a) * sin(b) + cos(a) * cos(b) * cos(longitudeDifference)
        // One nautical mile is one minute of arc.
        return atan2(hypot(across, ahead), along) / radiansPerDegree * 60
    }

    /// The initial heading of the great circle, from -180 to 180.
    public func bearing(to other: Coordinate) -> Degrees {
        let a = latitude * radiansPerDegree
        let b = other.latitude * radiansPerDegree
        let longitudeDifference = (other.longitude - longitude) * radiansPerDegree
        return atan2(
            sin(longitudeDifference) * cos(b),
            cos(a) * sin(b) - sin(a) * cos(b) * cos(longitudeDifference)
        ) / radiansPerDegree
    }
}

extension Coordinate {
    /// Returns a place in the neighborhood that does not tell where somebody is.
    ///
    /// - Parameter stepsPerDegree: With 100, the place is at most half a mile away, and with 10 less than five miles.
    package func rounded(stepsPerDegree: Double) -> Coordinate {
        Coordinate(
            clampingLatitude: (latitude * stepsPerDegree).rounded() / stepsPerDegree,
            longitude: (longitude * stepsPerDegree).rounded() / stepsPerDegree
        )
    }

    /// Returns a point on the way to another location in the neighborhood.
    func interpolated(to other: Coordinate, _ fraction: Double) -> Coordinate {
        Coordinate(
            clampingLatitude: latitude + (other.latitude - latitude) * fraction,
            longitude: longitude + signedDegrees(other.longitude - longitude) * fraction
        )
    }
}

extension [Coordinate] {
    /// The center of at least one location. They have to be in the same neighborhood.
    var center: Coordinate {
        let projection = LocalProjection(center: self[0])
        let points = map(projection.point)
        return projection.coordinate(
            of: LocalPoint(
                x: points.reduce(0) { $0 + $1.x } / Double(count),
                y: points.reduce(0) { $0 + $1.y } / Double(count)
            )
        )
    }
}
