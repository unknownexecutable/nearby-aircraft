import Foundation

/// An aircraft that will fly past the sun or the moon, as seen by the user.
public struct CelestialCrossing: Sendable, Identifiable {
    public struct ID: Hashable, Sendable {
        let address: AircraftAddress
        let body: CelestialBody
    }

    public let track: Track
    public let body: CelestialBody
    public let time: Timestamp
    public let bodyPosition: CelestialPosition

    public var id: ID { ID(address: track.address, body: body) }
}

extension SkyScene {
    /// How far ahead the predictions are exact enough.
    ///
    /// The sun and the moon are only half a degree wide. For aircraft that fly level at a high altitude, three of four crossings
    /// took place in recorded traffic. Five minutes ahead, it would be one of five.
    private static let crossingHorizon: Seconds = 90

    /// Returns the crossings in chronological order.
    package func celestialCrossings(after time: Timestamp, _ clock: CoreClock) -> [CelestialCrossing] {
        let times = stride(from: 0, through: Self.crossingHorizon, by: Trajectory.stepDuration).map { time + $0 }
        let candidates = flights.filter { flight in
            let track = flight.track
            return track.isCurrent(at: time) && (track.altitude.feet ?? 0) > 25_000 && abs(track.verticalRate) < 300
        }
        guard !candidates.isEmpty else { return [] }
        return CelestialBody.allCases.flatMap { body -> [CelestialCrossing] in
            let positions = times.map { body.position(from: area.center, at: clock.date(of: $0)) }
            // Lower, the air bends the light, and houses and trees are in the way.
            guard positions[0].elevation > 12 else { return [] }
            let directions = positions.map { LineOfSight(azimuth: $0.azimuth, elevation: $0.elevation) }
            return candidates.compactMap { flight in
                let path = times.map { flight.lineOfSight(at: $0, observerAltitude: groundElevation) }
                guard
                    let crossing = LineOfSight.meeting(of: path, with: directions, within: CelestialBody.angularRadius)
                else { return nil }
                return CelestialCrossing(
                    track: flight.track,
                    body: body,
                    time: time + crossing * Trajectory.stepDuration,
                    bodyPosition: positions[Int(crossing.rounded())]
                )
            }
        }.sorted { ($0.time, $0.track.address) < ($1.time, $1.track.address) }
    }
}

/// A unit vector from the eye of the user to something in the sky. It points east, north and up.
private struct LineOfSight {
    private let vector: SIMD3<Double>

    init(azimuth: Degrees, elevation: Degrees) {
        let (azimuth, elevation) = (azimuth * radiansPerDegree, elevation * radiansPerDegree)
        vector = SIMD3(sin(azimuth) * cos(elevation), cos(azimuth) * cos(elevation), sin(elevation))
    }

    /// - Parameter position: Relative to the user, in nautical miles.
    init(to position: SIMD3<Double>) { vector = position / position.length }

    /// Returns the step at which two paths are closest to each other, or `nil` if they never are close enough.
    static func meeting(of path: [LineOfSight?], with other: [LineOfSight], within angle: Degrees) -> Double? {
        var closest = (angle: angle, step: Double?.none)
        for step in 0..<(path.count - 1) {
            guard let start = path[step], let end = path[step + 1] else { continue }
            // In two seconds, an aircraft moves by a few degrees, which is nearly a straight line.
            let difference = start.vector - other[step].vector
            let change = end.vector - other[step + 1].vector - difference
            let squaredLength = change.dot(change)
            let fraction = squaredLength > 0 ? (-difference.dot(change) / squaredLength).clamped(to: 0...1) : 0
            let distance = (difference + fraction * change).length / radiansPerDegree
            if distance < closest.angle { closest = (distance, Double(step) + fraction) }
        }
        return closest.step
    }
}

extension Flight {
    fileprivate func lineOfSight(at time: Timestamp, observerAltitude: Feet) -> LineOfSight? {
        guard let point = trajectory.point(at: time), let altitude = point.altitude.feet else { return nil }
        // The ground curves away below the aircraft. At a distance of 20 miles, that is 350 feet.
        let drop = point.position.distance * point.position.distance / (2 * 3440)
        let height = (altitude + track.altimeterError - observerAltitude) / feetPerNauticalMile - drop
        return LineOfSight(to: SIMD3(point.position.x, point.position.y, height))
    }
}
