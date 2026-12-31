/// An aircraft and where it has been in the last half hour.
struct ObservedAircraft: Sendable {
    let track: Track
    /// Oldest first.
    let history: [HistoryPoint]

    /// Returns `nil` if the aircraft was not received at that time or was on the ground.
    func position(at time: Timestamp) -> (coordinate: Coordinate, altitude: Feet)? {
        guard let index = history.lastIndex(where: { $0.timestamp <= time }),
            let altitude = history[index].altitude.feet
        else { return nil }
        let point = history[index]
        guard index + 1 < history.count else {
            return time - point.timestamp < 15 ? (track.position(at: time), altitude) : nil
        }
        let next = history[index + 1]
        let duration = next.timestamp - point.timestamp
        guard duration < 45 else { return nil }
        let fraction = (time - point.timestamp) / duration
        let nextAltitude = next.altitude.feet ?? altitude
        return (
            point.position.interpolated(to: next.position, fraction), altitude + (nextAltitude - altitude) * fraction
        )
    }
}

// The limits below were chosen with 21 hours of recorded traffic around five cities, and with that of all military aircraft of
// one day.

extension ObservedAircraft {
    /// What the aircraft does by itself.
    var events: [EventObservation] {
        var events: [EventObservation] = []
        if track.isInDistress { events.append(event(.distress)) }
        if isSupersonic { events.append(event(.supersonic)) }
        if isDescendingRapidly { events.append(event(.rapidDescent)) }
        if let event = goAround ?? laps { events.append(event) }
        return events
    }

    private func event(_ kind: SkyEvent.Kind) -> EventObservation {
        EventObservation(kind: kind, aircraft: [track], place: track.position, start: track.timestamp)
    }

    /// Returns the last position that is at least this old.
    private func point(before duration: Seconds) -> HistoryPoint? {
        history.last { track.timestamp - $0.timestamp >= duration }
    }

    private var isSupersonic: Bool {
        guard track.airframe == .fighter, track.groundSpeed > 760, let earlier = point(before: 45) else { return false }
        // The calculated speeds of aircraft that do not send their position are too high now and then.
        let elapsed = track.timestamp - earlier.timestamp
        return track.source == .adsb && earlier.position.distance(to: track.position) / elapsed * 3600 > 720
    }

    private var isDescendingRapidly: Bool {
        // In normal operation, airliners and business jets descend with at most 5,900 feet per minute.
        guard track.airframe.isJet, track.airframe != .fighter, !track.isMilitary, let altitude = track.altitude.feet,
            let earlier = point(before: 55), let earlierAltitude = earlier.altitude.feet
        else { return false }
        let elapsed = track.timestamp - earlier.timestamp
        return earlierAltitude > 15_000 && elapsed < 75 && (earlierAltitude - altitude) / elapsed * 60 > 6000
    }

    /// The aircraft was about to land and climbs again. Business jets and aircraft without a flight number mostly do that for
    /// practice.
    private var goAround: EventObservation? {
        guard track.airframe.isAirliner, track.airline != nil, !track.isMilitary, track.verticalRate > 300,
            let altitude = track.altitude.feet, altitude < 15_000, let path = FlightPath(history)
        else { return nil }
        let recentPoints = path.points.filter { path.end.timestamp - $0.timestamp < 150 }
        guard let lowest = recentPoints.min(by: { $0.altitude < $1.altitude }), let heading = lowest.heading,
            altitude - lowest.altitude > 500,
            // After a takeoff, there is no higher point before the lowest one.
            path.points.contains(where: { $0.timestamp < lowest.timestamp && $0.altitude - lowest.altitude > 500 })
        else { return nil }

        let place = path.projection.coordinate(of: lowest.position)
        let surroundings = Atlas.bundled.runways(around: place, radius: 8)
        let position = surroundings.projection.point(of: place)
        let runways = surroundings.runways.compactMap { runway -> (name: String, offset: NauticalMiles)? in
            let relative = runway.relativePosition(of: position, heading: heading)
            guard lowest.altitude - runway.elevation < 1500, abs(relative.headingError) < 8,
                abs(relative.lateralOffset) < 0.3,
                (runway.displacement - runway.length...4).contains(relative.distanceToThreshold)
            else { return nil }
            return (runway.name, abs(relative.lateralOffset))
        }
        guard let runway = runways.min(by: { $0.offset < $1.offset }) else { return nil }
        return EventObservation(
            kind: .goAround,
            aircraft: [track],
            place: place,
            start: lowest.timestamp,
            runway: runway.name
        )
    }

    // MARK: Laps and circles

    private var laps: EventObservation? {
        guard isNearEarlierPosition, let path = FlightPath(history), let (kind, section) = laps(on: path) else {
            return nil
        }
        let place = path.projection.coordinate(of: section.center)
        if kind == .circling, !section.isAwayFromAirports(at: place) { return nil }
        return EventObservation(kind: kind, aircraft: [track], place: place, start: section.start)
    }

    /// Whether the aircraft can be flying in circles. A closer look at every aircraft would take too long.
    private var isNearEarlierPosition: Bool {
        let (duration, distance): (Seconds, NauticalMiles) =
            switch track.airframe {
            case _ where track.isMilitary: (900, 80)
            case .helicopter: (90, 2)
            case .lightSingle: (300, 3)
            default: (240, 14)
            }
        guard let earlier = point(before: duration) else { return track.isMilitary }
        return earlier.position.distance(to: track.position) < distance
    }

    private func laps(on path: FlightPath) -> (kind: SkyEvent.Kind, section: FlightPath.Section)? {
        switch track.airframe {
        case .helicopter:
            return (path.stay(within: 0.75, for: 300) ?? path.turn(of: 540, in: 300, within: 1)).map { (.circling, $0) }
        // Fighters and trainers practice maneuvers.
        case .fighter: return nil
        case .lightSingle where track.isMilitary: return nil
        // Student pilots fly a few circles in every lesson.
        case .lightSingle: return path.turn(of: 1440, in: 1200, within: 1.5).map { (.circling, $0) }
        case _ where track.isMilitary:
            // Between two places, no aircraft turns around at this altitude.
            if let turn = path.turn(of: 180, in: 900, within: 40), turn.lowestAltitude > 15_000 {
                return (track.isTanker ? .refueling : .militaryLaps, turn)
            }
        case .lightTwin, .longWing: break
        default:
            // The laps of those who wait have a radius of at least 3 miles, and the circles of aircraft with another job are smaller.
            if let turn = path.turn(of: 540, in: 840, within: 8), turn.lowestAltitude > 3000, turn.radius > 2.5 {
                return (.holding, turn)
            }
        }
        return path.turn(of: 720, in: 660, within: track.airframe.isJet ? 3 : 1.5).map { (.circling, $0) }
    }
}

extension FlightPath.Section {
    /// Whether the aircraft is neither parked nor in the traffic pattern of an airport.
    fileprivate func isAwayFromAirports(at place: Coordinate) -> Bool {
        // Parked helicopters often send an altitude.
        guard length > 0.3 else { return false }
        let runways = Atlas.bundled.runways(around: place, radius: 5).runways.map { runway in
            (distance: runway.closestPoint(to: LocalPoint(x: 0, y: 0)).distance, elevation: runway.elevation)
        }
        guard let closest = runways.min(by: { $0.distance < $1.distance }) else { return true }
        return closest.distance > 1.2 && lowestAltitude - closest.elevation > 300
    }
}

extension Track {
    fileprivate var isTanker: Bool { Self.tankers.contains(type) || isMilitary && Self.tankerAirliners.contains(type) }

    private static let tankers: Set<ShortCode> = ["K35E", "K35R"]
    /// The KC-46, the A330 MRTT and others have the type codes of the airliners that they are made from.
    private static let tankerAirliners: Set<ShortCode> = ["A310", "A332", "B762", "DC10"]
}
