import Foundation

/// The orbit of a satellite, described by its mean elements.
///
/// The calculation treats the orbit as an ellipse that slowly rotates because of the flattening of the Earth. For the
/// International Space Station, the error is about 10 seconds within a few days of the epoch. This is enough to tell the user
/// when and where to look, without a full SGP4 implementation.
struct Orbit: Sendable {
    /// The time to which the elements refer.
    var epoch: Date
    /// Revolutions per day.
    var meanMotion: Double
    /// Half of the first derivative of the mean motion, in revolutions per day squared.
    var meanMotionDerivative: Double
    var eccentricity: Double
    var inclination: Degrees
    /// The right ascension of the ascending node.
    var ascendingNode: Degrees
    var argumentOfPerigee: Degrees
    var meanAnomaly: Degrees

    private typealias Vector = SIMD3<Double>

    /// Kilometers in the equatorial coordinate system, whose x-axis points to the vernal equinox.
    private func position(at date: Date) -> Vector {
        let elapsed = date.timeIntervalSince(epoch)
        let elapsedDays = elapsed / 86_400
        let inclination = inclination * radiansPerDegree
        let angularSpeed = meanMotion * 2 * Double.pi / 86_400
        // Kepler's third law.
        let semiMajorAxis = pow(Earth.gravitationalParameter / angularSpeed / angularSpeed, 1.0 / 3)
        // The flattening of the Earth rotates the plane of the orbit, and the ellipse within it.
        let precession = 1.5 * Earth.j2 * pow(Earth.equatorialRadius / semiMajorAxis, 2) * angularSpeed

        let anomaly =
            meanAnomaly * radiansPerDegree + angularSpeed * elapsed
            + meanMotionDerivative * elapsedDays * elapsedDays * 2 * Double.pi
        let node = ascendingNode * radiansPerDegree - precession * cos(inclination) * elapsed
        let perigee =
            argumentOfPerigee * radiansPerDegree + precession * (2 - 2.5 * sin(inclination) * sin(inclination))
            * elapsed
        // The first terms of the series for the true anomaly and the radius. The orbit is almost a circle.
        let angle = perigee + anomaly + 2 * eccentricity * sin(anomaly)
        let radius = semiMajorAxis * (1 - eccentricity * cos(anomaly))
        return radius
            * Vector(
                cos(node) * cos(angle) - sin(node) * sin(angle) * cos(inclination),
                sin(node) * cos(angle) + cos(node) * sin(angle) * cos(inclination),
                sin(angle) * sin(inclination)
            )
    }

    // MARK: Position in the sky

    struct ObservedPosition {
        /// Negative if the satellite is below the horizon.
        let elevation: Degrees
        /// From 0 to 360.
        let azimuth: Degrees
        /// Whether the satellite is above the horizon and in sunlight while it is dark at the location of the observer.
        let isVisible: Bool
    }

    func observedPosition(from location: Coordinate, at date: Date) -> ObservedPosition {
        let satellite = position(at: date)
        let sun = Earth.directionOfSun(at: date)

        // The Earth is an ellipsoid that rotates relative to the stars.
        let latitude = location.latitude * radiansPerDegree
        let siderealAngle = Earth.siderealAngle(at: date, longitude: location.longitude) * radiansPerDegree
        let (sinLatitude, cosLatitude) = (sin(latitude), cos(latitude))
        let (sinAngle, cosAngle) = (sin(siderealAngle), cos(siderealAngle))
        let normalRadius =
            Earth.equatorialRadius / (1 - Earth.eccentricitySquared * sinLatitude * sinLatitude).squareRoot()
        let observer = Vector(
            normalRadius * cosLatitude * cosAngle,
            normalRadius * cosLatitude * sinAngle,
            (1 - Earth.eccentricitySquared) * normalRadius * sinLatitude
        )
        let zenith = Vector(cosLatitude * cosAngle, cosLatitude * sinAngle, sinLatitude)
        let north = Vector(-sinLatitude * cosAngle, -sinLatitude * sinAngle, cosLatitude)
        let east = Vector(-sinAngle, cosAngle, 0)

        let lineOfSight = satellite - observer
        let elevation = asin(lineOfSight.dot(zenith) / lineOfSight.length) / radiansPerDegree
        return ObservedPosition(
            elevation: elevation,
            azimuth: compassDegrees(atan2(lineOfSight.dot(east), lineOfSight.dot(north)) / radiansPerDegree),
            isVisible: elevation > 0 && Self.isDark(zenith: zenith, sun: sun) && Self.isInSunlight(satellite, sun: sun)
        )
    }

    /// Whether the sun is at least 6 degrees below the horizon.
    private static func isDark(zenith: Vector, sun: Vector) -> Bool { zenith.dot(sun) < -0.1 }

    /// The shadow of the Earth is treated as a cylinder.
    private static func isInSunlight(_ satellite: Vector, sun: Vector) -> Bool {
        let distanceTowardsSun = satellite.dot(sun)
        let distanceFromAxis = (satellite - sun * distanceTowardsSun).length
        return distanceTowardsSun > 0 || distanceFromAxis > Earth.shadowRadius
    }
}

extension SIMD3<Double> {
    fileprivate func dot(_ other: Self) -> Double { (self * other).sum() }
    fileprivate var length: Double { dot(self).squareRoot() }
}

/// Lengths are in kilometers.
private enum Earth {
    static let equatorialRadius = 6378.137
    /// The square of the eccentricity of the WGS 84 ellipsoid.
    static let eccentricitySquared = 0.00669438
    /// Includes the part of the atmosphere that blocks most of the light.
    static let shadowRadius = 6390.0
    /// In cubic kilometers per second squared.
    static let gravitationalParameter = 398_600.4418
    /// Describes the flattening in the gravitational field.
    static let j2 = 1.08263e-3

    /// Noon on January 1, 2000 is the reference of the astronomical formulas below.
    private static func daysSinceJ2000(_ date: Date) -> Double { date.timeIntervalSince1970 / 86_400 - 10_957.5 }

    /// The angle between a meridian and the vernal equinox.
    static func siderealAngle(at date: Date, longitude: Degrees) -> Degrees {
        280.46061837 + 360.98564736629 * daysSinceJ2000(date) + longitude
    }

    /// A unit vector with an error of about a hundredth of a degree.
    static func directionOfSun(at date: Date) -> SIMD3<Double> {
        let days = daysSinceJ2000(date)
        let meanAnomaly = (357.528 + 0.9856003 * days) * radiansPerDegree
        let eclipticLongitude = (280.46 + 0.9856474 * days + 1.915 * sin(meanAnomaly)) * radiansPerDegree
        let (cosObliquity, sinObliquity) = (0.91748, 0.39777)
        return SIMD3(
            cos(eclipticLongitude),
            cosObliquity * sin(eclipticLongitude),
            sinObliquity * sin(eclipticLongitude)
        )
    }
}
