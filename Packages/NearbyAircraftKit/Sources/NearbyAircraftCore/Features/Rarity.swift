/// Why an aircraft is worth pointing out, the most important reason first.
public enum Rarity: Int, Sendable, Comparable {
    case emergency
    case hijacking
    case radioFailure
    case military
    /// Of an aircraft that Boeing has just built.
    case testFlight
    /// Belongs to NASA or NOAA.
    case research
    /// Of a type of which less than 30 aircraft are in the air on an average day.
    case rareType
    /// The spotter log contains the type for the first time.
    case newType

    public static func < (left: Rarity, right: Rarity) -> Bool { left.rawValue < right.rawValue }

    /// Returns `nil` if the code is not one for an emergency.
    public init?(_ squawk: Squawk) {
        switch squawk {
        case .emergency: self = .emergency
        case .hijacking: self = .hijacking
        case .radioFailure: self = .radioFailure
        default: return nil
        }
    }
}

extension Track {
    /// Returns `nil` for an ordinary aircraft.
    ///
    /// - Parameter newTypes: See ``SpotterLog/Day/newTypes``.
    public func rarity(newTypes: Set<ShortCode> = []) -> Rarity? {
        if isInDistress, let reason = squawk.flatMap(Rarity.init) { return reason }
        let name = callsign.isEmpty ? registration : callsign
        // NASA also flies fighters.
        if name.hasPrefix("NASA") || name.hasPrefix("NOAA") { return .research }
        if isMilitary { return .military }
        if name.hasPrefix("BOE"), name.isDigit(at: 3) { return .testFlight }
        if let type = Atlas.bundled.aircraftType(type), type.scarcity >= .rare { return .rareType }
        return newTypes.contains(type) ? .newType : nil
    }
}
