/// Where an aircraft was in the sky at one moment.
package struct SkyObservation: Sendable {
    package let track: Track
    package let position: SkyPosition
    package let contact: AircraftCard.Contact

    package init(track: Track, position: SkyPosition, contact: AircraftCard.Contact) {
        self.track = track
        self.position = position
        self.contact = contact
    }
}

extension AircraftCore {
    /// Returns where the aircraft in the air were for the user at a time in the last minutes, or `nil` while it is not known where the
    /// user is or what flies there.
    package func observations(at time: Timestamp) async -> [SkyObservation]? {
        guard let scene = ownScene else { return nil }
        let (projection, elevation) = (LocalProjection(center: scene.area.center), scene.groundElevation)
        let date = environment.clock.date(of: time)
        return await trackStore.observedAircraft.compactMap { aircraft in
            let track = aircraft.track
            let position: LocalPoint
            let altitude: Feet
            if time >= scene.timestamp, let point = scene[track.address]?.trajectory.point(at: time) {
                guard let feet = point.altitude.feet else { return nil }
                (position, altitude) = (point.position, feet)
            } else {
                guard let point = aircraft.position(at: time) ?? aircraft.positionBeforeFirstReport(at: time) else {
                    return nil
                }
                (position, altitude) = (projection.point(of: point.coordinate), point.altitude)
            }
            guard position.distance <= scene.area.radius else { return nil }
            return SkyObservation(
                track: track,
                position: SkyPosition(of: position, altitude, observerAltitude: elevation),
                contact: AircraftCard.Contact(
                    date: date,
                    address: track.address,
                    name: track.name,
                    registration: track.registration,
                    distance: position.distance,
                    altitude: .feet(altitude)
                )
            )
        }
    }
}
