import Foundation

/// The airports that the aircraft in an area can have departed from.
struct DepartureAirports: Sendable {
    private struct Origin: Sendable {
        let airport: Atlas.Airport
        let location: LocalPoint
        /// Empty if their coordinates are unknown.
        let runways: [Runway]

        /// Returns the vector from the closest point of a runway to a position.
        func offset(of position: LocalPoint) -> LocalPoint {
            let points = runways.isEmpty ? [location] : runways.map { $0.closestPoint(to: position) }
            return points.map { LocalPoint(x: position.x - $0.x, y: position.y - $0.y) }
                .min { $0.distance < $1.distance } ?? position
        }
    }

    private struct Candidate {
        let airport: Atlas.Airport
        let distance: NauticalMiles
        /// Above the airport.
        let height: Feet
    }

    private let projection: LocalProjection
    private let origins: [Origin]

    private static let maximumDistance: NauticalMiles = 12

    init(around area: CoverageArea) {
        let radius = area.radius + Self.maximumDistance
        let runwaySet = Atlas.bundled.runways(around: area.center, radius: radius)
        let projection = runwaySet.projection
        let runways = Dictionary(grouping: runwaySet.runways) { ShortCode($0.name.prefix { $0 != " " }) }
        let box = BoundingBox(around: area.center, radius: radius)
        self.projection = projection
        origins = Atlas.bundled.airports(in: box, atLeast: .heliport, limit: 5000).map { airport in
            Origin(
                airport: airport,
                location: projection.point(of: airport.coordinate),
                runways: runways[airport.code] ?? []
            )
        }
    }

    /// Returns the airport that an aircraft has departed from, or `nil` if that is not certain.
    ///
    /// Only the first sighting tells. Right after the takeoff, the closest airport is the right one, but in New York or Los
    /// Angeles the aircraft is above another one a minute later.
    func origin(of track: Track) -> Atlas.Airport? {
        guard let sighting = track.firstSighting else { return nil }
        let isAirliner = track.airframe.isAirliner
        var candidates = origins.filter { origin in
            switch origin.airport.kind {
            case .heliport: track.airframe == .helicopter
            case .seaplaneBase: !isAirliner
            default: origin.runways.isEmpty || origin.runways.contains { $0.isSuitable(for: track.airframe) }
            }
        }.compactMap { candidate(for: sighting, from: $0) }
        // Airliners hardly ever depart from an airport without scheduled flights.
        if isAirliner, candidates.contains(where: \.airport.hasScheduledService) {
            candidates.removeAll { !$0.airport.hasScheduledService }
        }
        guard let closest = candidates.min(by: { $0.distance < $1.distance }) else { return nil }
        return closest.height < 1000 || candidates.count == 1 ? closest.airport : nil
    }

    private func candidate(for sighting: FirstSighting, from origin: Origin) -> Candidate? {
        let offset = origin.offset(of: projection.point(of: sighting.position))
        let distance = offset.distance
        let height = sighting.altitude - origin.airport.elevation
        // Departure procedures require a climb of at least 200 feet per mile, and none climbs more steeply than 900.
        guard distance < Self.maximumDistance, height < 3000,
            (200 * distance - 500...900 * distance + 2000).contains(height)
        else { return nil }
        let deviation = sighting.heading.map { abs(signedDegrees(offset.bearing - $0)) } ?? 180
        guard distance < 3 || deviation < 75 else { return nil }
        return Candidate(airport: origin.airport, distance: distance, height: height)
    }
}
