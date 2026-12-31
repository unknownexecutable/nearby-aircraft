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

    private typealias Vector = ObserverFrame.Vector

    /// In the coordinate system of an ``ObserverFrame``.
    private func position(at date: Date) -> Vector {
        let elapsed = date.timeIntervalSince(epoch)
        let elapsedDays = elapsed / 86_400
        let inclination = inclination * radiansPerDegree
        let angularSpeed = meanMotion * 2 * Double.pi / 86_400
        // Kepler's third law.
        let semiMajorAxis = pow(Earth.gravitationalParameter / angularSpeed / angularSpeed, 1.0 / 3)
        // The flattening of the Earth rotates the plane of the orbit, and the ellipse within it.
        let precession = 1.5 * Earth.j2 * pow(ObserverFrame.equatorialRadius / semiMajorAxis, 2) * angularSpeed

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
        /// Otherwise, it is in the shadow of the Earth.
        let isInSunlight: Bool
        /// Whether the satellite is above the horizon and in sunlight while it is dark at the location of the observer.
        let isVisible: Bool
    }

    func observedPosition(from location: Coordinate, at date: Date) -> ObservedPosition {
        let satellite = position(at: date)
        let sun = CelestialBody.sun.position(at: date)
        let directionOfSun = sun / sun.length
        let frame = ObserverFrame(at: location, on: date)
        let position = frame.skyPosition(of: satellite)
        let isInSunlight = Self.isInSunlight(satellite, sun: directionOfSun)
        return ObservedPosition(
            elevation: position.elevation,
            azimuth: position.azimuth,
            isInSunlight: isInSunlight,
            isVisible: position.elevation > 0 && isInSunlight
                && Self.isDark(zenith: frame.zenith, sun: directionOfSun)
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

/// Lengths are in kilometers.
private enum Earth {
    /// Includes the part of the atmosphere that blocks most of the light.
    static let shadowRadius = 6390.0
    /// In cubic kilometers per second squared.
    static let gravitationalParameter = 398_600.4418
    /// Describes the flattening in the gravitational field.
    static let j2 = 1.08263e-3
}
