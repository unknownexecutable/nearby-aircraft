import NearbyAircraftCore

/// Follows the beam and finds the aircraft that it meets, also while the user turns it.
struct BeamContacts {
    /// Where the beam was the last time.
    private var direction: Degrees?

    /// Returns the aircraft that the beam has met since the last time.
    mutating func advance(to direction: Degrees, _ flights: [NearbyFlight]) -> [NearbyFlight] {
        defer { self.direction = direction }
        guard let last = self.direction else { return [] }
        // Between two calls, it is never more than half a turn.
        let movement = signedDegrees(direction - last)
        return flights.filter { flight in
            let offset = signedDegrees(flight.skyPosition.azimuth - last)
            return movement > 0 ? offset > 0 && offset <= movement : offset < 0 && offset >= movement
        }
    }

    /// Returns how long the beam needs to the next aircraft if it turns by itself.
    func remainingTime(to flights: [NearbyFlight]) -> Seconds? {
        guard let direction else { return nil }
        return flights.map { compassDegrees($0.skyPosition.azimuth - direction) / 360 * ScopeDisplay.turnDuration }
            .min()
    }
}
