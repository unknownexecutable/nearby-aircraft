import Foundation

/// What the user has collected, for their iCloud. It accepts a megabyte, so the photos are missing.
///
/// Every later version of the app has to be able to read it, so a new property must be optional.
package struct CollectionCopy: Sendable, Codable, Equatable {
    package var firstContacts: [ShortCode: AircraftCard.Contact]
    package var firstSightings: [ShortCode: AircraftCard.Contact]
    package var airlines: [ShortCode: Date]
    package var countries: [ShortCode: Date]
    package var sightingDays: Set<LocalDay>
    /// The difficulties of the targets that the user has reached on each day.
    package var targets: [LocalDay: Set<DailyTarget.Difficulty>]
    /// See ``HandoffLog/Contents/points``.
    package var handoffCounts: [LocalDay: Int]
}

extension AircraftCore {
    package func collectionCopy() async throws -> CollectionCopy {
        let contents = try await collection.storedContents()
        return CollectionCopy(
            firstContacts: contents.cards.mapValues(\.firstContact),
            firstSightings: contents.cards.compactMapValues(\.firstSighting),
            airlines: contents.airlines,
            countries: contents.countries,
            sightingDays: contents.sightingDays,
            targets: try await dailyTargets.storedDifficulties(),
            handoffCounts: try await handoffs.storedCounts()
        )
    }

    /// Adds what another device of the user has collected. If both have a card, the earlier contact and sighting count.
    package func merge(_ copy: CollectionCopy) async throws {
        try await collection.merge(copy)
        try await dailyTargets.merge(copy.targets)
        try await handoffs.merge(copy.handoffCounts)
    }
}

extension AircraftCard.Contact: Codable {
    // Without the names of the properties, a copy of the collection needs only a third of the space.

    public init(from decoder: any Decoder) throws {
        var values = try decoder.unkeyedContainer()
        self.init(
            date: try values.decode(Date.self),
            address: try values.decode(AircraftAddress.self),
            name: try values.decode(String.self),
            registration: try values.decode(ShortCode.self),
            distance: try values.decode(NauticalMiles.self),
            altitude: try values.decodeIfPresent(Feet.self).map { .feet($0) } ?? .unknown
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.unkeyedContainer()
        try values.encode(date)
        try values.encode(address)
        try values.encode(name)
        try values.encode(registration)
        try values.encode(distance)
        try values.encode(altitude.feet)
    }
}
