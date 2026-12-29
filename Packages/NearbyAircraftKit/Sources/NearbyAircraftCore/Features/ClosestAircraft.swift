extension SkyScene {
    /// Returns the aircraft to highlight, or `nil` if there is none in the area.
    ///
    /// The choice is stable on purpose. Another aircraft takes over only when it is clearly closer. Otherwise the highlight
    /// would jump back and forth between two aircraft at about the same distance.
    ///
    /// - Parameter previous: The aircraft that is highlighted at the moment.
    public func closestAircraft(at time: Timestamp, previous: AircraftAddress? = nil) -> AircraftAddress? {
        let candidates = flights.compactMap { flight -> (flight: Flight, distance: NauticalMiles)? in
            guard let distance = flight.trajectory.point(at: time)?.position.distance, distance <= area.radius else {
                return nil
            }
            // An aircraft that approaches counts as a little closer.
            let laterDistance = flight.trajectory.point(at: time + 15)?.position.distance ?? distance
            return (flight, 0.7 * distance + 0.3 * laterDistance)
        }
        // Aircraft on the ground count only if there are no others.
        let airborne = candidates.filter { !$0.flight.track.altitude.isGround }
        let relevant = airborne.isEmpty ? candidates : airborne
        guard let closest = relevant.min(by: { $0.distance < $1.distance }) else { return nil }
        // Another aircraft has to be closer by 10 percent and a few hundred feet.
        if let current = relevant.first(where: { $0.flight.id == previous }),
            closest.distance > current.distance * 0.9 - 0.05
        {
            return previous
        }
        return closest.flight.id
    }
}
