public struct CoverageArea: Sendable, Hashable, Codable {
    public let center: Coordinate
    public let radius: NauticalMiles

    package init(center: Coordinate, radius: NauticalMiles) {
        self.center = center
        self.radius = radius
    }

    package func contains(_ coordinate: Coordinate) -> Bool { center.distance(to: coordinate) <= radius }

    func contains(_ other: CoverageArea) -> Bool {
        // Half a mile more or less comes from rounding the coordinates.
        center.distance(to: other.center) + other.radius <= radius + 0.5
    }
}

/// The aircraft in a response from a feed or from the receiver of the user.
struct TrafficScan: Sendable {
    /// `nil` for the receiver of the user.
    var provider: FeedProvider?
    /// The area that the scan covers completely, or `nil` if there is none, as for a query about particular aircraft.
    var coverage: CoverageArea?
    /// When the provider made the list.
    var timestamp: Timestamp
    var reports: [PositionReport]
    /// Only available for a query about a single address.
    var instruments: InstrumentReadings?
}
