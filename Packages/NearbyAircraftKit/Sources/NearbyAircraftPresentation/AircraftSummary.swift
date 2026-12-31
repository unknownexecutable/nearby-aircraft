import NearbyAircraftCore

/// What iOS shows about an aircraft outside of the app, for example after a question to Siri.
public struct AircraftSummary: Sendable, Identifiable {
    public let flight: NearbyFlight
    /// `nil` if it is unknown.
    public let type: AircraftType?
    /// What the user has collected of the type.
    let card: AircraftCard?
    /// Whether the user can say that they see it.
    public let isInView: Bool
    public let isFollowed: Bool
    /// What the user has gained, if this is the last aircraft that they have seen.
    public let sighting: Sighting?

    public var id: AircraftAddress { flight.id }

    /// Whether the user has seen an aircraft of this type.
    public var isSeen: Bool { card?.firstSighting != nil }
}
