/// The aircraft around a location, each with its predicted trajectory.
///
/// Between two scans, a renderer asks each flight for its position at the time of every frame.
public struct SkyScene: Sendable {
    /// After this time the predictions are too uncertain to be shown as live.
    public static let validity: Seconds = 360

    public let area: CoverageArea
    public let timestamp: Timestamp
    /// The aircraft that are in the area or will enter it while the scene is valid. The ones that come closest are first, and
    /// aircraft on the ground are last.
    public let flights: [Flight]
    /// In chronological order.
    public let landings: [PredictedLanding]
    /// The next pass of each aircraft over the center, in chronological order.
    public let overheadPasses: [UpcomingPass]
    /// How far magnetic north lies east of true north, or `nil` if too few aircraft reveal it.
    package let magneticVariation: Degrees?
    package let runwaySet: RunwaySet

    /// Of the trajectories and runways.
    public var projection: LocalProjection { runwaySet.projection }
    /// An estimate for the center.
    package var groundElevation: Feet { runwaySet.groundElevation }

    /// An estimate for another place.
    package func groundElevation(near position: LocalPoint) -> Feet { runwaySet.groundElevation(near: position) }
}

extension SkyScene {
    /// - Parameter previous: The scene on the screen. The aircraft continue from where it shows them.
    init(
        of snapshot: TrackSnapshot,
        in area: CoverageArea,
        at time: Timestamp,
        includesGroundTraffic: Bool = false,
        previous: SkyScene? = nil
    ) {
        let runwaySet: RunwaySet
        if let previous, previous.area == area {
            runwaySet = previous.runwaySet
        } else {
            // Aircraft at the edge can land a little further away.
            runwaySet = Atlas.bundled.runways(around: area.center, radius: area.radius + 20)
        }
        let projection = runwaySet.projection
        // At 600 knots an aircraft comes 60 miles closer while the scene is valid.
        let tracks = snapshot.tracks(in: BoundingBox(around: area.center, radius: area.radius + 60), at: time)
        let magneticVariation = tracks.magneticVariation
        let displayed = previous?.displayedPositions(at: time, on: projection) ?? [:]
        let flights = tracks.compactMap { track -> Flight? in
            guard includesGroundTraffic || !track.altitude.isGround,
                let trajectory = track.trajectory(from: time, among: runwaySet, magneticVariation: magneticVariation)
            else { return nil }
            let closestDistance = trajectory.closestDistance(within: Self.validity)
            guard closestDistance <= area.radius else { return nil }
            return Flight(
                track: track,
                trajectory: displayed[track.address].map(trajectory.blended) ?? trajectory,
                closestDistance: closestDistance
            )
        }.sorted {
            ($0.track.altitude.isGround ? 1 : 0, $0.closestDistance, $0.id)
                < ($1.track.altitude.isGround ? 1 : 0, $1.closestDistance, $1.id)
        }
        let overheadPasses = flights.overheadPasses(after: time, observerAltitude: runwaySet.groundElevation)
        self.init(
            area: area,
            timestamp: time,
            flights: flights,
            landings: flights.landings.stabilized(by: previous?.landings ?? []),
            overheadPasses: overheadPasses.stabilized(by: previous?.overheadPasses ?? []),
            magneticVariation: magneticVariation,
            runwaySet: runwaySet
        )
    }

    public subscript(address: AircraftAddress) -> Flight? { flights.first { $0.id == address } }

    /// Returns when the last of the aircraft was received if that is minutes ago. Everything in the scene is then a prediction.
    public func outdatedReception(at time: Timestamp) -> Timestamp? {
        flights.lazy.map(\.track).outdatedReception(at: time)
    }

    /// Returns where the scene shows its aircraft at a later time, in the projection of its successor.
    private func displayedPositions(
        at time: Timestamp,
        on projection: LocalProjection
    ) -> [AircraftAddress: DisplayedPosition] {
        guard time - timestamp <= Self.validity else { return [:] }
        return flights.reduce(into: [:]) { positions, flight in
            guard let point = flight.trajectory.point(at: time) else { return }
            let coordinate = self.projection.coordinate(of: point.position)
            positions[flight.id] = DisplayedPosition(position: projection.point(of: coordinate), heading: point.heading)
        }
    }
}

public struct Flight: Sendable, Identifiable {
    public let track: Track
    /// Positions are relative to the center of the scene.
    package let trajectory: Trajectory
    /// To the center, while the scene is valid.
    let closestDistance: NauticalMiles

    public var id: AircraftAddress { track.address }
}
