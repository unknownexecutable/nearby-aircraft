/// What the map should show.
package struct MapRequest: Sendable, Equatable {
    package var viewport: MapViewport
    package var traffic: TrafficSelection

    package init(viewport: MapViewport, traffic: TrafficSelection = TrafficSelection()) {
        self.viewport = viewport
        self.traffic = traffic
    }
}

/// Which aircraft the map should show.
package struct TrafficSelection: Sendable, Equatable {
    package var filter = TrackFilter()
    /// Are always shown, such as the aircraft that the user has selected.
    package var pinnedAircraft: Set<AircraftAddress> = []
    package var includesGroundTraffic = false

    package init() {}

    /// - Parameters:
    ///   - altitude: The altitude and the ground speed at the moment that the map shows. In a recording, it is not the latest.
    func includes(_ track: Track, altitude: Altitude, groundSpeed: Knots) -> Bool {
        if pinnedAircraft.contains(track.address) { return true }
        guard includesGroundTraffic || !altitude.isGround else { return false }
        return filter.matches(track, altitude: altitude, groundSpeed: groundSpeed)
    }
}
