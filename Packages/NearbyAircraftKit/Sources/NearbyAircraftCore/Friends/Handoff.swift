import Foundation

/// An aircraft that flies from one user to a friend, who can take it over.
public struct Handoff: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    package let recipient: FriendProfile.ID
    public let aircraft: AircraftAddress
    /// The name of the flight.
    public let name: String
    public let type: ShortCode
    /// When the aircraft comes into view of the recipient.
    public let viewDate: Date
    /// Where it appears, clockwise from north.
    public let azimuth: Degrees

    /// Both users get them as soon as the recipient has seen the aircraft.
    public static let points = 5

    package init(
        id: UUID,
        recipient: FriendProfile.ID,
        aircraft: AircraftAddress,
        name: String,
        type: ShortCode,
        viewDate: Date,
        azimuth: Degrees
    ) {
        self.id = id
        self.recipient = recipient
        self.aircraft = aircraft
        self.name = name
        self.type = type
        self.viewDate = viewDate
        self.azimuth = azimuth
    }

    /// Whether the recipient can still see the aircraft. It is in view for about 10 minutes.
    package func isCurrent(at date: Date) -> Bool { date < viewDate + 900 }
}

extension FriendProfile {
    /// Whether an aircraft heads for the user, and whether they could see it within half an hour.
    package func isAhead(of track: Track) -> Bool {
        guard let place, let heading = track.heading else { return false }
        let distance = track.position.distance(to: place)
        // Friends in the same town see the same aircraft.
        return distance < 20 || distance < 250 && abs(signedDegrees(track.position.bearing(to: place) - heading)) < 60
    }
}

extension AircraftCore {
    /// Returns when an aircraft comes into view of a friend, or `nil` if it will not within the next 25 minutes.
    package func upcomingView(of address: AircraftAddress, for friend: FriendProfile) async -> UpcomingView? {
        let week = LocalDay(environment.clock.date, in: environment.timeZone).week
        guard friend.isActive(inWeek: week), let place = friend.place, let track = trackStore.snapshot[address] else {
            return nil
        }
        return await routes.upcomingView(of: track, from: place, at: environment.clock.now)
    }

    /// Remembers that the user hands off an aircraft. The friend gets to know it with the next profile of the user.
    package func handOff(_ view: UpcomingView, to friend: FriendProfile) async throws {
        let handoff = Handoff(
            id: UUID(),
            recipient: friend.id,
            aircraft: view.id,
            name: view.track.name,
            type: view.track.type,
            viewDate: environment.clock.date(of: view.time),
            azimuth: view.position.azimuth
        )
        try await handoffs.add(handoff)
    }
}
