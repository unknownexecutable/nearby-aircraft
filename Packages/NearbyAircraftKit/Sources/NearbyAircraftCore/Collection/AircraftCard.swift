import Foundation

/// What the user has collected of a type of aircraft.
public struct AircraftCard: Sendable, Hashable, Identifiable {
    /// An aircraft of the type at one moment.
    public struct Contact: Sendable, Hashable {
        public let date: Date
        public let address: AircraftAddress
        /// The name of the flight.
        public let name: String
        /// Empty if it is unknown.
        public let registration: ShortCode
        /// Over the ground.
        public let distance: NauticalMiles
        public let altitude: Altitude

        package init(
            date: Date,
            address: AircraftAddress,
            name: String,
            registration: ShortCode,
            distance: NauticalMiles,
            altitude: Altitude
        ) {
            self.date = date
            self.address = address
            self.name = name
            self.registration = registration
            self.distance = distance
            self.altitude = altitude
        }
    }

    public let type: ShortCode
    /// The highest one that the type has had since the user got the card. An update of the atlas never takes points away.
    public let scarcity: AircraftType.Scarcity
    /// The first one that came into the area around the user.
    package let firstContact: Contact
    /// The first one that the user has seen with their own eyes.
    package internal(set) var firstSighting: Contact?

    public var id: ShortCode { type }

    package init(
        type: ShortCode,
        scarcity: AircraftType.Scarcity,
        firstContact: Contact,
        firstSighting: Contact? = nil
    ) {
        self.type = type
        self.scarcity = scarcity
        self.firstContact = firstContact
        self.firstSighting = firstSighting
    }
}
