import Foundation

/// A pass of the International Space Station that is visible to the naked eye.
public struct SpaceStationPass: Sendable, Hashable {
    public struct Point: Sendable, Hashable {
        public let date: Date
        /// From 0 to 360.
        public let azimuth: Degrees
        /// Above the horizon.
        public let elevation: Degrees
    }

    /// The part of the pass during which the station is in sunlight, with a point every 20 seconds.
    public let points: [Point]
    /// When the station is highest in the sky.
    public let peak: Point
    /// The way before and after that part, where the station is in the shadow of the Earth or the sky is too bright.
    public let (hiddenStart, hiddenEnd): ([Point], [Point])
    /// Whether the station appears in the middle of the sky, because the sun reaches it there.
    public let comesOutOfShadow: Bool
    public let entersShadow: Bool
    public var start: Point { points[0] }
    public var end: Point { points[points.count - 1] }

    /// Returns where the station is at a time, or the first or the last point if that is before or after the pass.
    public func point(closestTo date: Date) -> Point {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } ?? start
    }

    /// Returns `nil` for a pass that is hardly worth going outside.
    init?(
        _ points: [Point],
        hiddenStart: [Point] = [],
        hiddenEnd: [Point] = [],
        comesOutOfShadow: Bool = false,
        entersShadow: Bool = false
    ) {
        guard points.count >= 5, let peak = points.max(by: { $0.elevation < $1.elevation }), peak.elevation >= 19.5
        else {
            return nil
        }
        self.points = points
        self.peak = peak
        (self.hiddenStart, self.hiddenEnd) = (hiddenStart, hiddenEnd)
        (self.comesOutOfShadow, self.entersShadow) = (comesOutOfShadow, entersShadow)
    }
}

/// What is known about the next pass.
public enum SpaceStationForecast: Sendable, Hashable {
    case pass(SpaceStationPass)
    /// Not in the next ten days.
    case notVisible
    /// Without a location or a connection.
    case unknown
}

extension Orbit {
    /// Below this elevation, trees and buildings usually block the view.
    private static let minimumElevation: Degrees = 10

    /// Returns the current or the next pass within 10 days, or `nil` if there is none.
    func nextVisiblePass(over location: Coordinate, after start: Date) -> SpaceStationPass? {
        func isAboveMinimum(_ date: Date) -> Bool {
            observedPosition(from: location, at: date).elevation > Self.minimumElevation
        }
        var date = start
        while date < start + 10 * 86_400 {
            guard isAboveMinimum(date) else {
                date += 60
                continue
            }
            while isAboveMinimum(date - 10), date > start - 600 { date -= 10 }
            var points: [SpaceStationPass.Point] = []
            var (hiddenStart, hiddenEnd) = (points, points)
            var (comesOutOfShadow, entersShadow) = (false, false)
            while isAboveMinimum(date) {
                let position = observedPosition(from: location, at: date)
                let point = SpaceStationPass.Point(
                    date: date,
                    azimuth: position.azimuth,
                    elevation: position.elevation
                )
                if position.isVisible {
                    points.append(point)
                } else if points.isEmpty {
                    hiddenStart.append(point)
                    comesOutOfShadow = !position.isInSunlight
                } else {
                    if hiddenEnd.isEmpty { entersShadow = !position.isInSunlight }
                    hiddenEnd.append(point)
                }
                date += 20
            }
            let pass = SpaceStationPass(
                points,
                hiddenStart: hiddenStart,
                hiddenEnd: hiddenEnd,
                comesOutOfShadow: comesOutOfShadow,
                entersShadow: entersShadow
            )
            if let pass, pass.end.date > start { return pass }
            date += 60
        }
        return nil
    }
}

extension Orbit: Decodable {
    /// The names in the format of CelesTrak.
    private enum CodingKeys: String, CodingKey {
        case epoch = "EPOCH"
        case meanMotion = "MEAN_MOTION"
        case meanMotionDerivative = "MEAN_MOTION_DOT"
        case eccentricity = "ECCENTRICITY"
        case inclination = "INCLINATION"
        case ascendingNode = "RA_OF_ASC_NODE"
        case argumentOfPerigee = "ARG_OF_PERICENTER"
        case meanAnomaly = "MEAN_ANOMALY"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Such as `2026-12-26T04:04:20.616384`, without a time zone.
        let format = Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: true)
        epoch = try format.parse(container.decode(String.self, forKey: .epoch))
        meanMotion = try container.decode(Double.self, forKey: .meanMotion)
        meanMotionDerivative = try container.decode(Double.self, forKey: .meanMotionDerivative)
        eccentricity = try container.decode(Double.self, forKey: .eccentricity)
        inclination = try container.decode(Double.self, forKey: .inclination)
        ascendingNode = try container.decode(Double.self, forKey: .ascendingNode)
        argumentOfPerigee = try container.decode(Double.self, forKey: .argumentOfPerigee)
        meanAnomaly = try container.decode(Double.self, forKey: .meanAnomaly)
        // The Space Station makes 15.5 revolutions per day. With impossible elements, the search for a pass might never end.
        guard (14...17).contains(meanMotion), (0...0.1).contains(eccentricity) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "This is not a low orbit."))
        }
    }
}

struct SpaceStationService: Sendable {
    let gateway: RequestGateway

    private static let policy = RequestPolicy(server: "celestrak.org", minimumInterval: 10, timeout: 5)
    /// The orbit is updated a few times per day.
    private static let maximumAge: Seconds = 86_400
    /// After two weeks, the error becomes too large.
    private static let maximumAgeOffline: Seconds = 14 * 86_400

    func nextPass(over location: Coordinate, after date: Date) async throws -> SpaceStationPass? {
        // 25544 is the catalog number of the station.
        guard let url = URL(string: "https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=json") else {
            return nil
        }
        let orbits = try await gateway.fetch(
            url,
            from: Self.policy,
            priority: .routine,
            maximumAge: Self.maximumAge,
            staleIfError: Self.maximumAgeOffline
        ) { try JSONDecoder().decode([Orbit].self, from: $0) }
        return orbits.first?.nextVisiblePass(over: location, after: date)
    }
}
