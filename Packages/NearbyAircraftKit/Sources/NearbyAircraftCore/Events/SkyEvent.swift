import Foundation

/// Something that aircraft do and that is worth a look.
public struct SkyEvent: Sendable, Hashable, Codable, Identifiable {
    /// The most important one is first.
    public enum Kind: String, Sendable, Codable, CaseIterable {
        /// The crew has selected the code for an emergency, a hijacking or a failure of the radio.
        case distress
        /// A jet descends about twice as fast as usual, for example after a loss of cabin pressure.
        case rapidDescent
        case supersonic
        /// An airliner breaks off its approach.
        case goAround
        case formation
        /// A tanker flies laps, as it does while it refuels others. Those hardly ever transmit their position.
        case refueling
        /// Several aircraft have lost their satellite navigation.
        case interference
        /// Another military aircraft flies laps. Nobody can tell why.
        case militaryLaps
        /// An airliner waits for its approach.
        case holding
        /// Helicopters stay above one place, or another aircraft flies in small circles.
        case circling
    }

    public struct Aircraft: Sendable, Hashable, Codable, Identifiable {
        public let address: AircraftAddress
        public let name: String
        public let type: ShortCode
        /// Empty if it is unknown or might be a private person.
        public let `operator`: String

        public var id: AircraftAddress { address }

        init(_ track: Track) {
            address = track.address
            name = track.name
            type = track.type
            self.operator = track.details?.operator ?? ""
        }
    }

    public let id: UUID
    public let kind: Kind
    /// Everyone who has taken part in it, in the order of arrival.
    public internal(set) var aircraft: [Aircraft]
    /// The center of the circles, or where the aircraft were last.
    public internal(set) var place: Coordinate
    public let start: Date
    /// When it was last noticed.
    public internal(set) var end: Date
    public internal(set) var isOver = false
    /// Such as `SFO 28R`, only after a missed approach.
    public let runway: String?
    /// The code that the crew has selected, only in distress.
    public let squawk: Squawk?
}
