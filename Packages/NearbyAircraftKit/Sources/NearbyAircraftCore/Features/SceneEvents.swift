public struct PredictedLanding: Sendable, Identifiable, CountdownEvent {
    public let track: Track
    /// The airport and the runway, such as `SFO 28R`.
    public let runway: String
    /// When the aircraft crosses the threshold.
    public let time: Timestamp

    public var id: AircraftAddress { track.address }

    func isSameEvent(as other: PredictedLanding) -> Bool { id == other.id && runway == other.runway }
}

/// A moment at which an aircraft is high in the sky for the user.
public struct UpcomingPass: Sendable, Identifiable, CountdownEvent {
    public let track: Track
    public let time: Timestamp
    /// Relative to the center of the scene.
    public let position: LocalPoint

    public var id: AircraftAddress { track.address }

    func isSameEvent(as other: UpcomingPass) -> Bool { id == other.id }
}

extension [Flight] {
    /// The landings in chronological order.
    var landings: [PredictedLanding] {
        compactMap { flight in
            flight.trajectory.landing.flatMap { landing in
                // Without a name it is most likely a private or closed runway.
                guard !landing.runway.name.isEmpty else { return nil }
                return PredictedLanding(track: flight.track, runway: landing.runway.name, time: landing.time)
            }
        }.sorted { $0.time < $1.time }
    }

    /// The next pass of each aircraft after a time, in chronological order.
    func overheadPasses(after time: Timestamp, observerAltitude: Feet) -> [UpcomingPass] {
        compactMap { flight in
            // An aircraft that is about to land next to the user does not pass over.
            if let landing = flight.trajectory.landing, landing.time - time < 60 { return nil }
            let passes = flight.trajectory.overheadPasses(observerAltitude: observerAltitude)
            return passes.first { $0.time > time }.map { pass in
                UpcomingPass(track: flight.track, time: pass.time, position: pass.position)
            }
        }.sorted { $0.time < $1.time }
    }
}
