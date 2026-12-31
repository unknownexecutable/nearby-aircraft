import Foundation

/// A place on the ground and its directions, relative to the stars.
///
/// The x-axis of the coordinate system points to the vernal equinox and the z-axis to the North Pole. Lengths are in kilometers
/// from the center of the Earth.
struct ObserverFrame {
    typealias Vector = SIMD3<Double>

    private let zenith: Vector
    private let north: Vector
    private let east: Vector
    private let location: Vector

    static let equatorialRadius = 6378.137
    /// The square of the eccentricity of the WGS 84 ellipsoid.
    private static let eccentricitySquared = 0.00669438

    init(at location: Coordinate, on date: Date) {
        // The Earth rotates relative to the stars.
        let angle = (280.460_618 + 360.985_647_366 * date.daysSinceJ2000 + location.longitude) * radiansPerDegree
        let latitude = location.latitude * radiansPerDegree
        let (sinLatitude, cosLatitude) = (sin(latitude), cos(latitude))
        let (sinAngle, cosAngle) = (sin(angle), cos(angle))
        zenith = Vector(cosLatitude * cosAngle, cosLatitude * sinAngle, sinLatitude)
        north = Vector(-sinLatitude * cosAngle, -sinLatitude * sinAngle, cosLatitude)
        east = Vector(-sinAngle, cosAngle, 0)

        let normalRadius =
            Self.equatorialRadius / (1 - Self.eccentricitySquared * sinLatitude * sinLatitude).squareRoot()
        self.location =
            normalRadius
            * Vector(
                cosLatitude * cosAngle,
                cosLatitude * sinAngle,
                (1 - Self.eccentricitySquared) * sinLatitude
            )
    }

    /// Returns where an object in space is in the sky.
    func skyPosition(of object: Vector) -> CelestialPosition {
        let lineOfSight = object - location
        return CelestialPosition(
            azimuth: compassDegrees(atan2(lineOfSight.dot(east), lineOfSight.dot(north)) / radiansPerDegree),
            elevation: asin(lineOfSight.dot(zenith) / lineOfSight.length) / radiansPerDegree
        )
    }
}

extension Date {
    /// Noon on January 1, 2000 is the reference of astronomical formulas.
    var daysSinceJ2000: Double { timeIntervalSince1970 / 86_400 - 10_957.5 }
}

extension SIMD3<Double> {
    package func dot(_ other: Self) -> Double { (self * other).sum() }
    var length: Double { dot(self).squareRoot() }
}
