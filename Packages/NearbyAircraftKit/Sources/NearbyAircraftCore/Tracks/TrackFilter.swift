/// Which aircraft to show on the map, or to be notified about.
///
/// All conditions have to hold. One that is empty or `nil` always holds, and an unknown value never does: an aircraft
/// without an altitude is neither above nor below 2,000 feet.
public struct TrackFilter: Sendable, Hashable, Codable {
    package var groups: Set<AircraftGroup> = []
    public var minimumAltitude: Feet?
    public var maximumAltitude: Feet?
    public var minimumSpeed: Knots?
    public var maximumSpeed: Knots?
    /// The three-letter codes of airlines.
    package var airlines: Set<ShortCode> = []
    package var types: [NamePattern] = []
    /// Callsigns or registrations.
    package var names: [NamePattern] = []
    /// The two-letter codes of the countries of registration.
    package var countries: Set<String> = []
    public var isInDistress = false

    public init() {}

    public var isEmpty: Bool { self == TrackFilter() }

    func matches(_ track: Track) -> Bool {
        matches(track, altitude: track.altitude, groundSpeed: track.groundSpeed)
    }

    /// Checks the conditions with another altitude and ground speed than the latest ones.
    func matches(_ track: Track, altitude: Altitude, groundSpeed: Knots) -> Bool {
        if isInDistress, !track.isInDistress { return false }
        if !groups.isEmpty, !groups.contains(AircraftGroup(of: track)) { return false }
        if minimumAltitude != nil || maximumAltitude != nil {
            guard let altitude = altitude.feet, altitude >= minimumAltitude ?? -.infinity,
                altitude <= maximumAltitude ?? .infinity
            else { return false }
        }
        if minimumSpeed != nil || maximumSpeed != nil {
            // In the air, 0 means that the speed is unknown.
            guard groundSpeed > 0 || altitude.isGround, groundSpeed >= minimumSpeed ?? 0,
                groundSpeed <= maximumSpeed ?? .infinity
            else { return false }
        }
        if !airlines.isEmpty, !track.callsign.isAirlineCallsign || !airlines.contains(track.callsign.prefix(3)) {
            return false
        }
        if !types.isEmpty, !types.contains(where: { $0.matches(track.type) }) { return false }
        if !names.isEmpty, !names.contains(where: { $0.matches(track.callsign) || $0.matches(track.registration) }) {
            return false
        }
        if !countries.isEmpty {
            guard let country = Atlas.bundled.country(of: track.address), countries.contains(country) else {
                return false
            }
        }
        return true
    }
}

/// Kinds of aircraft that people have a word for. Each aircraft belongs to exactly one.
public enum AircraftGroup: String, Sendable, Codable, CaseIterable {
    /// Includes freighters and other large aircraft.
    case airliners
    case businessJets
    case lightAircraft
    case helicopters
    case military

    init(of track: Track) {
        self =
            if track.isMilitary {
                .military
            } else {
                switch track.airframe {
                case .fourEngineAirliner, .widebody, .narrowbody, .propellerAirliner, .propellerTransport,
                    .jetTransport:
                    .airliners
                case .businessJet: .businessJets
                case .lightTwin, .lightSingle: .lightAircraft
                case .helicopter: .helicopters
                // Collectors and contractors of air forces fly these as well.
                case .fighter, .longWing: .military
                }
            }
    }
}

/// A pattern for names. `?` stands for any character, and `*` at the end for any continuation, as in `B73*`.
package struct NamePattern: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    package let text: String

    package init(_ text: String) { self.text = text.uppercased().filter { !$0.isWhitespace } }

    package init(stringLiteral value: String) { self.init(value) }

    package func matches(_ name: ShortCode) -> Bool {
        let name = name.string
        let pattern = text.prefix { $0 != "*" }
        guard !name.isEmpty, text.hasSuffix("*") ? name.count >= pattern.count : name.count == pattern.count else {
            return false
        }
        return zip(name, pattern).allSatisfy { $0 == $1 || $1 == "?" }
    }
}
