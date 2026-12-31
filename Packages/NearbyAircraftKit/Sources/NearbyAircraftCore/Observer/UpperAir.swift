import Foundation

/// The temperature and the wind between 24,000 and 40,000 feet, measured with the altimeters of the aircraft there.
///
/// Every aircraft sends its altitude twice: from the pressure of the air, and from satellite navigation. In the standard
/// atmosphere, both are the same. The colder the air is, the faster its pressure falls with the height, so the change of the
/// difference with the altitude tells the temperature. Its change from place to place tells the wind, which blows along the
/// lines on which a level of equal pressure has the same height.
///
/// In recorded traffic, the temperature typically differed by a degree from what the aircraft reported themselves. The wind
/// differed by 7 knots around London, but by 19 around Los Angeles. So where several aircraft reveal the wind, theirs counts.
public struct UpperAir: Sendable {
    public struct Wind: Sendable {
        /// Where it comes from, clockwise from north.
        public let direction: Degrees
        public let speed: Knots
        /// Whether it comes from the instruments of several aircraft. Otherwise it is calculated, and less certain.
        public let isMeasured: Bool

        /// The component in the direction of flight. A headwind is negative.
        public func tailwind(on heading: Degrees) -> Knots { -cos((direction - heading) * radiansPerDegree) * speed }
    }

    public static let altitudes: ClosedRange<Feet> = 24_000...40_000
    private static let maximumDistance: NauticalMiles = 100

    /// How many aircraft have measured it.
    public let aircraftCount: Int
    private let difference: AltitudeDifference
    /// Around this place, it has been measured.
    private let center: Coordinate
    /// The latest one of each aircraft in the wider surroundings, as a vector that points to where the air moves.
    private let winds: [(altitude: Feet, velocity: LocalPoint)]

    /// Returns `nil` if there are too few aircraft.
    ///
    /// - Parameter reports: Can contain several positions of an aircraft.
    init?(from reports: [PositionReport], around center: Coordinate) {
        guard let difference = AltitudeDifference(from: reports, around: center) else { return nil }
        self.difference = difference
        aircraftCount = difference.aircraftCount
        self.center = center
        winds = Self.winds(in: reports, around: center)
        // In degrees Celsius.
        let errors = [Self.altitudes.lowerBound, Self.altitudes.upperBound].map { altitude in
            StandardAtmosphere.temperature(at: altitude) * difference.verticalSlopeError(at: altitude)
        }
        guard errors.allSatisfy({ $0 < 2.5 }) else { return nil }
    }

    /// Whether the air is about the same at another place.
    public func isKnown(at place: Coordinate) -> Bool { center.distance(to: place) < Self.maximumDistance }

    /// In degrees Celsius.
    public func temperature(at altitude: Feet) -> Double {
        StandardAtmosphere.temperature(at: altitude) * (1 + difference.verticalSlope(at: altitude)) - 273.15
    }

    private static func winds(
        in reports: [PositionReport],
        around center: Coordinate
    ) -> [(altitude: Feet, velocity: LocalPoint)] {
        var latest: [AircraftAddress: PositionReport] = [:]
        for report in reports where report.wind != nil && center.distance(to: report.position) < maximumDistance {
            if let last = latest[report.address], last.timestamp >= report.timestamp { continue }
            latest[report.address] = report
        }
        return latest.values.compactMap { report in
            guard let altitude = report.altitude.feet, let (direction, speed) = report.wind else { return nil }
            let angle = direction * radiansPerDegree
            return (altitude, LocalPoint(x: -speed * sin(angle), y: -speed * cos(angle)))
        }
    }

    /// Returns `nil` if it is unknown.
    public func wind(at altitude: Feet) -> Wind? { measuredWind(at: altitude) ?? calculatedWind(at: altitude) }

    /// Returns what most of the aircraft at about this altitude say, or `nil` if there are less than three.
    private func measuredWind(at altitude: Feet) -> Wind? {
        let velocities = winds.filter { abs($0.altitude - altitude) <= 1500 }.map(\.velocity)
        guard velocities.count >= 3 else { return nil }
        return Wind(velocities.map(\.x).median, velocities.map(\.y).median, isMeasured: true)
    }

    /// Returns `nil` if the pressure is not known well enough, and near the equator, where the wind does not follow it.
    private func calculatedWind(at altitude: Feet) -> Wind? {
        guard abs(center.latitude) > 15 else { return nil }
        // The speed at which the rotation of the earth balances the slope, for a slope of one foot per mile.
        let speedPerSlope =
            9.80665 / (2 * 7.2921e-5 * sin(center.latitude * radiansPerDegree)) * (0.3048 / 1852) * 1.943844
        guard difference.horizontalSlopeError(at: altitude) * abs(speedPerSlope) < 15 else { return nil }
        let slope = difference.horizontalSlope(at: altitude)
        return Wind(-speedPerSlope * slope.y, speedPerSlope * slope.x, isMeasured: false)
    }
}

extension UpperAir.Wind {
    /// - Parameters:
    ///   - east: How fast the air moves to the east.
    ///   - north: How fast it moves to the north.
    fileprivate init(_ east: Knots, _ north: Knots, isMeasured: Bool) {
        self.init(
            direction: compassDegrees(atan2(-east, -north) / radiansPerDegree),
            speed: hypot(east, north),
            isMeasured: isMeasured
        )
    }
}

extension [Double] {
    /// The array must not be empty.
    fileprivate var median: Double { sorted()[count / 2] }
}

/// The satellite altitude minus the pressure altitude, in feet. It changes with the altitude and from place to place, and the
/// second change also depends on the altitude.
private struct AltitudeDifference {
    let aircraftCount: Int
    private var coefficients: [Double]
    private var equations: LeastSquares
    /// How much a single aircraft usually differs from the rest.
    private var scatter: Feet

    private static let radius: NauticalMiles = 200
    private static let altitudes: ClosedRange<Feet> = 22_000...45_000
    /// How large the coefficients usually are. This only matters where few aircraft fly.
    private static let usualSizes: [Feet] = [3000, 800, 250, 250, 600, 600, 300, 300, 150, 150, 150]

    /// - Parameter position: Relative to the center.
    private static func factors(at position: LocalPoint, _ altitude: Feet) -> [Double] {
        let (x, y, z) = (position.x / 100, position.y / 100, relative(altitude))
        return [1, z, z * z, z * z * z, x, y, x * z, y * z, x * x, x * y, y * y]
    }

    private static func relative(_ altitude: Feet) -> Double { (altitude - 32_000) / 10_000 }

    init?(from reports: [PositionReport], around center: Coordinate) {
        let projection = LocalProjection(center: center)
        var addresses: Set<AircraftAddress> = []
        let samples = reports.compactMap { report -> (factors: [Double], value: Feet)? in
            guard report.source == .adsb, let altitude = report.altitude.feet, Self.altitudes.contains(altitude),
                let satelliteAltitude = report.geometricAltitude, center.distance(to: report.position) < Self.radius
            else { return nil }
            addresses.insert(report.address)
            return (Self.factors(at: projection.point(of: report.position), altitude), satelliteAltitude - altitude)
        }
        guard addresses.count >= 40 else { return nil }
        aircraftCount = addresses.count
        coefficients = [samples.map(\.value).median] + Array(repeating: 0, count: Self.usualSizes.count - 1)
        (equations, scatter) = (LeastSquares(unknownCount: coefficients.count), 0)
        for _ in 0..<8 {
            let deviations = samples.map { abs($0.value - Self.sum($0.factors, coefficients)) }
            scatter = max(40, 1.5 * deviations.median)
            equations = LeastSquares(unknownCount: coefficients.count)
            for (index, size) in Self.usualSizes.enumerated() {
                var factors = [Double](repeating: 0, count: coefficients.count)
                factors[index] = scatter / size
                equations.add(factors, equals: 0, weight: 1)
            }
            for (sample, deviation) in zip(samples, deviations) {
                // Some transmitters are wrong by hundreds of feet.
                equations.add(sample.factors, equals: sample.value, weight: min(1, 1.5 * scatter / max(1, deviation)))
            }
            guard let solution = equations.solution else { return nil }
            coefficients = solution
        }
    }

    private static func sum(_ factors: [Double], _ coefficients: [Double]) -> Double {
        zip(factors, coefficients).reduce(0) { $0 + $1.0 * $1.1 }
    }

    // MARK: Slopes

    private static func verticalSlopeFactors(at altitude: Feet) -> [Double] {
        let z = relative(altitude)
        return [0, 1, 2 * z, 3 * z * z, 0, 0, 0, 0, 0, 0, 0].map { $0 / 10_000 }
    }

    /// In feet per foot, at the center.
    func verticalSlope(at altitude: Feet) -> Double { Self.sum(Self.verticalSlopeFactors(at: altitude), coefficients) }

    func verticalSlopeError(at altitude: Feet) -> Double {
        scatter * equations.deviation(of: Self.verticalSlopeFactors(at: altitude))
    }

    private static func horizontalSlopeFactors(at altitude: Feet) -> (x: [Double], y: [Double]) {
        let z = relative(altitude)
        return (
            [0, 0, 0, 0, 1, 0, z, 0, 0, 0, 0].map { $0 / 100 },
            [0, 0, 0, 0, 0, 1, 0, z, 0, 0, 0].map { $0 / 100 }
        )
    }

    /// In feet per mile, at the center.
    func horizontalSlope(at altitude: Feet) -> LocalPoint {
        let factors = Self.horizontalSlopeFactors(at: altitude)
        return LocalPoint(x: Self.sum(factors.x, coefficients), y: Self.sum(factors.y, coefficients))
    }

    func horizontalSlopeError(at altitude: Feet) -> Double {
        let factors = Self.horizontalSlopeFactors(at: altitude)
        return scatter * hypot(equations.deviation(of: factors.x), equations.deviation(of: factors.y))
    }
}
