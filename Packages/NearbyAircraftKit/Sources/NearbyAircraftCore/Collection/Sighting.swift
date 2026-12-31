import Foundation

/// What the user has gained by seeing an aircraft.
public struct Sighting: Sendable, Hashable {
    /// `nil` if it is unknown.
    public let type: ShortCode?
    /// Whether it is the first aircraft of its type that the user has seen.
    public let isNewType: Bool
    /// The targets of the day that the user has reached with it.
    public let targets: [DailyTarget]
    /// Including those for the targets, but not those for a handoff.
    public let points: Int
    /// When the user has seen the very same aircraft before.
    public let lastMeeting: Date?
}

/// The aircraft is not high enough above the horizon, or not received any more.
public struct AircraftNotInViewError: Error {}

extension AircraftCore {
    /// Adds an aircraft that the user sees at the moment to their collection.
    ///
    /// - Throws: ``AircraftNotInViewError``, or a `DatabaseError` if it cannot be stored.
    public func addSighting(of address: AircraftAddress) async throws -> Sighting {
        let time = environment.clock.now
        guard let scene = ownScene, let flight = scene[address], scene.isInView(flight, at: time),
            let contact = flight.contact(at: time, on: environment.clock.date)
        else { throw AircraftNotInViewError() }
        return try await addSighting(of: flight.track, contact)
    }

    /// Adds an aircraft that is on a photo of the user.
    package func addSighting(of track: Track, _ contact: AircraftCard.Contact) async throws -> Sighting {
        await collection.load()
        let seenTypes = collection.contents.value?.seenTypes ?? []
        let lastMeeting = try await collection.lastSighting(of: track.address, before: contact.date)
        let points = try await collection.addSighting(of: track, contact)
        let targets = try await dailyTargets.addSighting(of: track, at: contact.altitude, seenTypes: seenTypes)
        let card = collection.contents.value?.cards[track.type]
        return Sighting(
            type: card?.type,
            isNewType: card != nil && !seenTypes.contains(track.type),
            targets: targets,
            points: targets.reduce(points) { $0 + $1.difficulty.points },
            lastMeeting: lastMeeting
        )
    }

    /// Returns when the user has last seen this very aircraft, before its current flight. `nil` if they never have.
    public func lastSighting(of address: AircraftAddress) async -> Date? {
        do {
            return try await collection.lastSighting(of: address, before: environment.clock.date)
        } catch {
            environment.logError("The sightings of an aircraft cannot be loaded: \(error)")
            return nil
        }
    }
}

extension AircraftCore {
    /// Takes a sighting back, because it was another aircraft.
    package func removeSighting(_ contact: AircraftCard.Contact) async throws {
        try await collection.removeSighting(contact)
        try await reopenTargets()
    }

    /// Takes back that the user has ever seen a type, and removes the photo from its card.
    package func removeSightings(of type: ShortCode) async throws {
        try await collection.removeSightings(of: type)
        try await photos.removePicture(of: type)
        try await reopenTargets()
    }

    private func reopenTargets() async throws {
        let today = LocalDay(environment.clock.date, in: environment.timeZone)
        try await dailyTargets.removeSolutions(except: try await collection.namesOfSeenAircraft(on: today))
    }
}
