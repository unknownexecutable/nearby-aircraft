import NearbyAircraftCore

/// The aircraft that stand out in the traffic around the user.
public struct SkyRecords: Sendable {
    public enum Kind: Sendable, CaseIterable {
        case rarest
        case oldest
        case highest
        case fastest
    }

    public struct Record: Sendable, Identifiable {
        public let kind: Kind
        public let flight: NearbyFlight

        public var id: Kind { kind }
    }

    /// Each aircraft appears only once.
    public let records: [Record]

    public init(in scene: SkyScene, at time: Timestamp) {
        var flights = scene.nearbyFlights(at: time).filter { !$0.altitude.isGround }
        var records: [Record] = []
        for kind in Kind.allCases {
            let candidates = flights.compactMap { flight in kind.rank(of: flight).map { (flight, rank: $0) } }
            guard let (flight, _) = candidates.max(by: { $0.rank < $1.rank }) else { continue }
            records.append(Record(kind: kind, flight: flight))
            flights.removeAll { $0.id == flight.id }
        }
        self.records = records
    }
}

extension SkyRecords.Kind {
    /// The aircraft with the highest rank holds the record. Returns `nil` for one that cannot have it.
    fileprivate func rank(of flight: NearbyFlight) -> Double? {
        switch self {
        case .rarest:
            guard let type = Atlas.bundled.aircraftType(flight.track.type), type.scarcity > .common else { return nil }
            return -type.dailyCount
        case .oldest: return flight.track.details.flatMap { Double($0.year) }.map { -$0 }
        case .highest: return flight.altitude.feet
        case .fastest: return flight.track.groundSpeed.isFinite ? flight.track.groundSpeed : nil
        }
    }
}
