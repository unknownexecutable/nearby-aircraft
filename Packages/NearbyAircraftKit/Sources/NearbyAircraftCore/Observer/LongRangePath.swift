import Foundation

/// The most likely path of an aircraft in the next 25 minutes, in the projection of an observer.
///
/// A ``Trajectory`` is accurate for some minutes. This path only tells whether an aircraft comes into view at all, and about
/// when. In the recorded traffic around four cities, 92 percent of the aircraft that were expected did so if their destination
/// was known, and 79 percent of the others, almost all within 3 minutes of the expected time.
struct LongRangePath {
    private let start: LocalPoint
    private let heading: Degrees
    private let groundSpeed: Knots
    private let altitude: Feet
    private let verticalRate: FeetPerMinute
    private let destination: (distance: NauticalMiles, elevation: Feet)?

    /// How far ahead the path is worth anything.
    private var duration: Seconds { Self.duration(hasDestination: destination != nil) }

    private static func duration(hasDestination: Bool) -> Seconds { hasDestination ? 1500 : 900 }

    /// Slower aircraft can fly anywhere.
    private static let minimumSpeed: Knots = 120
    /// Closer to the destination, the way depends on the runway.
    private static let minimumDistanceToDestination: NauticalMiles = 20

    /// Returns `nil` if the aircraft can fly anywhere.
    ///
    /// - Parameter destination: `nil` if it is unknown.
    init?(of track: Track, at time: Timestamp, to destination: Atlas.Airport?, seenFrom observer: Coordinate) {
        guard let altitude = track.altitude.feet, let heading = track.heading, track.groundSpeed > Self.minimumSpeed,
            destination != nil || track.keepsDirection
        else { return nil }
        let position = track.position(at: time)
        let (distance, bearing) = (observer.distance(to: position), observer.bearing(to: position) * radiansPerDegree)
        start = LocalPoint(x: distance * sin(bearing), y: distance * cos(bearing))
        self.altitude = altitude
        groundSpeed = track.groundSpeed
        verticalRate = track.verticalRate
        self.destination = destination.map { (position.distance(to: $0.coordinate), $0.elevation) }
        var direction = heading
        // Farther away, aircraft follow the airways.
        if let destination, position.distance(to: destination.coordinate) < 120 {
            direction = position.bearing(to: destination.coordinate)
        }
        // At the place of the aircraft, north is another direction than at that of the observer.
        let longitudeDifference = signedDegrees(position.longitude - observer.longitude)
        self.heading =
            direction - longitudeDifference * sin((position.latitude + observer.latitude) / 2 * radiansPerDegree)
    }

    /// Whether an aircraft can come into view at all. This needs no destination, so it tells for which aircraft it is worth to
    /// load the route.
    static func canLead(_ track: Track, to observer: Coordinate) -> Bool {
        let hasFlightNumber = track.callsign.isAirlineCallsign
        guard let altitude = track.altitude.feet, let heading = track.heading, track.groundSpeed > minimumSpeed,
            hasFlightNumber || track.keepsDirection
        else { return false }
        let highestAltitude = track.verticalRate > 300 ? max(altitude, 36_000) : altitude
        let visibleDistance = highestAltitude / feetPerNauticalMile / tan(SkyScene.minimumElevation * radiansPerDegree)
        let distance = track.position.distance(to: observer)
        let flownDistance = track.groundSpeed * duration(hasDestination: hasFlightNumber) / 3600
        guard distance < visibleDistance + flownDistance else { return false }
        // Close to the observer, it may still turn around, and on the way to its destination a little.
        let angle = signedDegrees(track.position.bearing(to: observer) - heading)
        let passingDistance = distance * abs(sin(angle * radiansPerDegree))
        return distance < 40 || abs(angle) < 75 && passingDistance < visibleDistance + (hasFlightNumber ? 30 : 0)
    }

    /// Returns `nil` where nobody knows the path any more.
    private func point(after delay: Seconds) -> TrajectoryPoint? {
        let distance = groundSpeed * delay / 3600
        var altitude = altitude
        if verticalRate > 300 {
            // The higher an aircraft is, the more slowly it climbs.
            altitude = min(altitude + 0.6 * verticalRate * delay / 60, max(altitude, 36_000))
        } else if verticalRate < -300 {
            altitude = max(altitude + verticalRate * delay / 60, min(altitude, 3000))
        }
        if let destination {
            let remainingDistance = destination.distance - distance
            guard remainingDistance > Self.minimumDistanceToDestination else { return nil }
            // A descent takes about 3 miles for 1,000 feet, and the way is a little longer than the direct one.
            let descent = 300 * max(remainingDistance - 15, remainingDistance / 2)
            altitude = min(altitude, destination.elevation + descent)
        }
        let angle = heading * radiansPerDegree
        return TrajectoryPoint(
            position: LocalPoint(x: start.x + distance * sin(angle), y: start.y + distance * cos(angle)),
            heading: heading,
            groundSpeed: groundSpeed,
            altitude: .feet(altitude)
        )
    }

    /// Returns after which time the aircraft is high enough above the horizon to be seen, and where. `nil` if it will not be.
    func firstView(observerAltitude: Feet) -> (delay: Seconds, position: SkyPosition)? {
        for delay in stride(from: 0, through: duration, by: 10) {
            guard let point = point(after: delay) else { return nil }
            let position = SkyPosition(of: point, observerAltitude: observerAltitude)
            if position.elevation >= SkyScene.minimumElevation { return (delay, position) }
        }
        return nil
    }
}

extension Track {
    /// Without a schedule, only aircraft on a long flight do.
    fileprivate var keepsDirection: Bool { altitude.feet ?? 0 > 18_000 && verticalRate > -300 }
}
