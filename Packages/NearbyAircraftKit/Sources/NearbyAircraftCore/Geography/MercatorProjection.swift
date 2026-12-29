import Foundation

/// The projection of the map. At the center, one unit is one nautical mile.
public struct MercatorProjection: Sendable, Hashable {
    public let center: Coordinate
    let milesPerDegree: Double
    private let centerY: Double

    public init(center: Coordinate) {
        self.center = center
        milesPerDegree = 60 * cos(center.latitude.clamped(to: -89...89) * radiansPerDegree)
        centerY = Self.y(ofLatitude: center.latitude)
    }

    /// The vertical position in degrees of longitude. The poles would be infinitely far away.
    static func y(ofLatitude latitude: Degrees) -> Double {
        atanh(sin(latitude.clamped(to: -89...89) * radiansPerDegree)) / radiansPerDegree
    }

    static func latitude(ofY y: Double) -> Degrees { asin(tanh(y * radiansPerDegree)) / radiansPerDegree }

    public func point(of coordinate: Coordinate) -> LocalPoint {
        point(east: signedDegrees(coordinate.longitude - center.longitude), latitude: coordinate.latitude)
    }

    /// - Parameter east: The longitude relative to the center. It is not wrapped, so that an aircraft that leaves the map on
    ///   one side does not appear on the other.
    func point(east: Degrees, latitude: Degrees) -> LocalPoint {
        LocalPoint(x: east * milesPerDegree, y: (Self.y(ofLatitude: latitude) - centerY) * milesPerDegree)
    }

    public func coordinate(of point: LocalPoint) -> Coordinate {
        Coordinate(
            clampingLatitude: Self.latitude(ofY: point.y / milesPerDegree + centerY),
            longitude: center.longitude + point.x / milesPerDegree
        )
    }

    /// The length of a nautical mile on the map, which stretches towards the poles.
    func scale(at latitude: Degrees) -> Double {
        milesPerDegree / (60 * cos(latitude.clamped(to: -89...89) * radiansPerDegree))
    }
}
