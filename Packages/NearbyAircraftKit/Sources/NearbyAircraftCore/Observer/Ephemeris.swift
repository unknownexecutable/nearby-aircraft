import Foundation

/// The two bodies that an aircraft can cover.
public enum CelestialBody: Sendable, Hashable, CaseIterable {
    case sun
    case moon

    /// Half of its diameter in the sky. It varies by up to seven percent.
    static let angularRadius: Degrees = 0.265
}

/// Where a celestial body is in the sky, for an observer on the ground.
public struct CelestialPosition: Sendable, Hashable {
    /// From 0 to 360.
    public let azimuth: Degrees
    /// Above the horizon.
    public let elevation: Degrees
}

extension CelestialBody {
    /// Returns the position with an error of about a tenth of the diameter of the body.
    ///
    /// The formulas are the largest terms of those in "Astronomical Algorithms" by Jean Meeus.
    public func position(from location: Coordinate, at date: Date) -> CelestialPosition {
        ObserverFrame(at: location, on: date).skyPosition(of: position(at: date))
    }

    /// Returns the position in the coordinate system of an ``ObserverFrame``.
    func position(at date: Date) -> ObserverFrame.Vector {
        // The difference between the time of the planets and that of clocks is about 69 seconds.
        let days = date.daysSinceJ2000 + 69 / 86_400
        let (longitude, latitude, parallax) = eclipticPosition(days: days)
        let (l, b) = (longitude * radiansPerDegree, latitude * radiansPerDegree)
        // The equator is inclined to the orbit of the Earth.
        let obliquity = (23.4393 - 3.563e-7 * days) * radiansPerDegree
        let (y, z) = (cos(b) * sin(l), sin(b))
        let direction = ObserverFrame.Vector(
            cos(b) * cos(l),
            y * cos(obliquity) - z * sin(obliquity),
            y * sin(obliquity) + z * cos(obliquity)
        )
        return direction * (ObserverFrame.equatorialRadius / sin(parallax * radiansPerDegree))
    }

    /// Returns the position relative to the orbit of the Earth.
    ///
    /// The parallax is the angle under which the radius of the Earth appears from there.
    private func eclipticPosition(days: Double) -> (longitude: Degrees, latitude: Degrees, parallax: Degrees) {
        func sine(_ degrees: Degrees) -> Double { sin(degrees * radiansPerDegree) }
        let sunAnomaly = 357.5291 + 0.985_600_28 * days
        guard self == .moon else {
            let center = 1.9148 * sine(sunAnomaly) + 0.02 * sine(2 * sunAnomaly)
            // Includes the aberration.
            return (280.4665 + 0.985_647_36 * days + center - 0.0057, 0, 0.0024)
        }
        let meanLongitude = 218.3165 + 13.176_396_48 * days
        let elongation = 297.8502 + 12.190_749_12 * days
        let anomaly = 134.9634 + 13.064_992_95 * days
        let node = 93.2721 + 13.229_350_24 * days

        /// The sum of terms with a factor and the multiples of the elongation, both anomalies and the distance from the node.
        func sum(_ terms: [(Double, Double, Double, Double, Double)]) -> Double {
            terms.reduce(0) { sum, term in
                sum + term.0 * sine(term.1 * elongation + term.2 * sunAnomaly + term.3 * anomaly + term.4 * node)
            }
        }
        let longitude = sum([
            (6.2888, 0, 0, 1, 0), (1.2740, 2, 0, -1, 0), (0.6583, 2, 0, 0, 0), (0.2136, 0, 0, 2, 0),
            (-0.1851, 0, 1, 0, 0), (-0.1143, 0, 0, 0, 2), (0.0588, 2, 0, -2, 0), (0.0571, 2, -1, -1, 0),
            (0.0533, 2, 0, 1, 0), (0.0458, 2, -1, 0, 0), (-0.0409, 0, 1, -1, 0), (-0.0347, 1, 0, 0, 0),
            (-0.0304, 0, 1, 1, 0), (0.0153, 2, 0, 0, -2), (-0.0125, 0, 0, 1, 2), (0.0110, 0, 0, 1, -2),
            (0.0107, 4, 0, -1, 0), (0.0100, 0, 0, 3, 0), (0.0085, 4, 0, -2, 0), (-0.0079, 2, 1, -1, 0),
            (-0.0068, 2, 1, 0, 0), (-0.0052, 1, 0, -1, 0), (0.0050, 1, 1, 0, 0), (0.0040, 2, -1, 1, 0),
        ])
        let latitude = sum([
            (5.1281, 0, 0, 0, 1), (0.2806, 0, 0, 1, 1), (0.2777, 0, 0, 1, -1), (0.1732, 2, 0, 0, -1),
            (0.0554, 2, 0, -1, 1), (0.0463, 2, 0, -1, -1), (0.0326, 2, 0, 0, 1), (0.0172, 0, 0, 2, 1),
            (0.0093, 2, 0, 1, -1), (0.0088, 0, 0, 2, -1), (0.0082, 2, -1, 0, -1), (0.0043, 2, 0, -2, -1),
        ])
        func cosine(_ degrees: Degrees) -> Double { cos(degrees * radiansPerDegree) }
        let parallax =
            0.9508 + 0.0518 * cosine(anomaly) + 0.0095 * cosine(2 * elongation - anomaly)
            + 0.0078 * cosine(2 * elongation) + 0.0028 * cosine(2 * anomaly)
        return (meanLongitude + longitude, latitude, parallax)
    }
}
