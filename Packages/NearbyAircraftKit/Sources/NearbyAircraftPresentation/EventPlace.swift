import NearbyAircraftCore

/// Where something happens, as somebody on the ground would describe it.
public struct EventPlace: Sendable, Hashable {
    /// From the user.
    public let distance: NauticalMiles
    /// As seen by the user.
    public let direction: Degrees
    /// The closest one.
    public let city: String?

    init(_ place: Coordinate, seenFrom location: Coordinate) {
        distance = location.distance(to: place)
        direction = location.bearing(to: place)
        city = Atlas.bundled.city(near: place)?.name
    }
}

/// What is happening around the user, and what has happened there.
public struct EventList: Sendable {
    /// The most important ones are first, and among those the closest.
    public let current: [SkyEvent]
    /// The latest ones are first.
    public let past: [SkyEvent]
    private let location: Coordinate

    /// The surroundings of a map can be anywhere in the world.
    private static let maximumDistance: NauticalMiles = 150

    init(_ events: [SkyEvent], around location: Coordinate) {
        let nearby = events.map { (event: $0, distance: location.distance(to: $0.place)) }
            .filter { $0.distance < Self.maximumDistance }
        // Around a large city, somebody flies in circles nearly all the time.
        let ranks = Dictionary(uniqueKeysWithValues: zip(SkyEvent.Kind.allCases, 0...))
        current = nearby.filter { !$0.event.isOver }
            .sorted { (ranks[$0.event.kind] ?? 0, $0.distance) < (ranks[$1.event.kind] ?? 0, $1.distance) }.map(\.event)
        past = nearby.map(\.event).filter(\.isOver).sorted { $0.end > $1.end }
        self.location = location
    }

    public func place(of event: SkyEvent) -> EventPlace { EventPlace(event.place, seenFrom: location) }
}
