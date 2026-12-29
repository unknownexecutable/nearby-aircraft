/// The aircraft on the map, each with its predicted trajectory.
///
/// A renderer draws every frame from the same picture until there are new tracks or the map has moved far. Neither gestures
/// nor the movement of the aircraft ever wait for a new one.
public struct MapPicture: Sendable {
    public struct Aircraft: Sendable, Identifiable {
        public let track: Track
        /// In the ``MapPicture/projection``.
        package let trajectory: Trajectory

        public var id: AircraftAddress { track.address }

        /// Returns `nil` if the aircraft has landed.
        ///
        /// - Parameter displayed: Where the previous picture shows the aircraft. It continues from there.
        fileprivate init?(
            _ track: Track,
            at time: Timestamp,
            on projection: MercatorProjection,
            runways: RunwaySet?,
            magneticVariation: Degrees?,
            displayed: (position: Coordinate, heading: Degrees)?
        ) {
            let runways = runways ?? RunwaySet(projection: LocalProjection(center: track.position), runways: [])
            guard
                var trajectory = track.trajectory(
                    from: time,
                    among: runways,
                    magneticVariation: magneticVariation,
                    duration: validity + 30
                )
            else { return nil }
            if let (position, heading) = displayed {
                let position = DisplayedPosition(position: runways.projection.point(of: position), heading: heading)
                trajectory = trajectory.blended(from: position)
            }
            self.track = track
            self.trajectory = trajectory.converted(from: runways.projection, to: projection)
        }
    }

    package let request: MapRequest
    public let projection: MercatorProjection
    /// The most important ones are last, so that they are drawn on top of the others.
    public let aircraft: [Aircraft]
    /// The number of aircraft on the screen that match the filter.
    public let totalCount: Int
    /// How many of them are missing because there is no room.
    public let hiddenCount: Int

    /// Larger than the screen, so that the user can move the map.
    private let bounds: BoundingBox
    private let runways: RunwayCells
    private let revision: Int
    private let timestamp: Timestamp

    /// After this time a new picture is needed even without new tracks, because the trajectories end.
    static let validity: Seconds = 60
    /// As a fraction of the screen, on each side.
    private static let margin = 0.25
    /// On a map of a larger area, the last minute of an approach is shorter than a symbol.
    private static let maximumMilesPerPointWithRunways = 1.0

    /// - Parameter previous: The picture on the screen. The aircraft continue from where it shows them.
    init(for request: MapRequest, of snapshot: TrackSnapshot, at time: Timestamp, previous: MapPicture? = nil) {
        // After a pause of the app, there is nothing on the screen to continue from.
        let previous = previous.flatMap { time - $0.timestamp <= Self.validity ? $0 : nil }
        let viewport = request.viewport
        let visibleArea = viewport.boundingBox
        let bounds = viewport.boundingBox(expandedBy: Self.margin)
        let projection = viewport.projection
        let displayed = Dictionary(uniqueKeysWithValues: previous?.aircraft.map { ($0.id, $0.trajectory) } ?? [])

        let candidates = snapshot.tracks.values.compactMap { track -> Decluttering.Candidate? in
            let position = track.position(at: time)
            guard bounds.contains(position),
                request.traffic.includes(track, altitude: track.altitude, groundSpeed: track.groundSpeed)
            else { return nil }
            return Decluttering.Candidate(
                track: track,
                position: projection.point(of: position),
                isPinned: request.traffic.pinnedAircraft.contains(track.address),
                wasShown: displayed[track.address] != nil,
                isVisible: visibleArea.contains(position)
            )
        }
        let selection = Decluttering.select(candidates, milesPerPoint: viewport.milesPerPoint)
        let tracks = selection.map(\.track)
        let magneticVariations = RegionalMagneticVariation(tracks)
        let showsRunways = viewport.milesPerPoint < Self.maximumMilesPerPointWithRunways
        let landingTracks = showsRunways ? tracks.filter(\.mayBeLanding) : []
        let runways = RunwayCells(around: landingTracks.map(\.position), in: bounds, previous: previous?.runways)

        self.request = request
        self.projection = projection
        self.bounds = bounds
        self.runways = runways
        revision = snapshot.revision
        timestamp = time
        let shown = selection.compactMap { candidate -> (aircraft: Aircraft, isVisible: Bool)? in
            let track = candidate.track
            var displayedPosition: (Coordinate, Degrees)?
            if let previous, let point = displayed[track.address]?.point(at: time) {
                displayedPosition = (previous.projection.coordinate(of: point.position), point.heading)
            }
            return Aircraft(
                track,
                at: time,
                on: projection,
                runways: track.mayBeLanding ? runways[track.position] : nil,
                magneticVariation: magneticVariations[track.position],
                displayed: displayedPosition
            ).map { ($0, candidate.isVisible) }
        }
        aircraft = shown.map(\.aircraft)
        hiddenCount = candidates.count { $0.isVisible } - selection.count { $0.isVisible }
        totalCount = hiddenCount + shown.count { $0.isVisible }
    }

    /// Returns when the last of the aircraft was received if that is minutes ago. Everything in the picture is then a prediction.
    public func outdatedReception(at time: Timestamp) -> Timestamp? {
        aircraft.lazy.map(\.track).outdatedReception(at: time)
    }

    /// Whether the picture is still the right one.
    func isCurrent(for request: MapRequest, _ snapshot: TrackSnapshot, at time: Timestamp) -> Bool {
        // At another scale, there is room for more or for fewer aircraft.
        let scale = request.viewport.pointsPerDegree / self.request.viewport.pointsPerDegree
        return self.request.traffic == request.traffic && (0.8...1.25).contains(scale)
            && bounds.contains(request.viewport.boundingBox)
            && revision == snapshot.revision && time - timestamp < Self.validity
    }
}

/// The magnetic variation in squares of 5 degrees. A map can show half a continent, over which it changes a lot.
private struct RegionalMagneticVariation {
    private let variations: [SIMD2<Int>: Degrees]

    init(_ tracks: [Track]) {
        variations = Dictionary(grouping: tracks) { Self.region(of: $0.position) }.compactMapValues(\.magneticVariation)
    }

    subscript(position: Coordinate) -> Degrees? { variations[Self.region(of: position)] }

    private static func region(of position: Coordinate) -> SIMD2<Int> {
        SIMD2(Int((position.latitude / 5).rounded(.down)), Int((position.longitude / 5).rounded(.down)))
    }
}

extension Track {
    fileprivate var mayBeLanding: Bool {
        guard let altitude = altitude.feet, airframe != .helicopter, groundSpeed >= 45 else { return false }
        // The highest airports are above 14,000 feet. From above 20,000 feet, nobody lands during the short prediction.
        return altitude < 20_000 && verticalRate <= 300
    }
}

extension Trajectory {
    fileprivate func converted(from local: LocalProjection, to map: MercatorProjection) -> Trajectory {
        let east = signedDegrees(local.center.longitude - map.center.longitude)
        return mapPositions { position in
            map.point(
                east: east + position.x / max(local.milesPerDegreeOfLongitude, 1e-6),
                latitude: local.center.latitude + position.y / 60
            )
        }
    }
}
