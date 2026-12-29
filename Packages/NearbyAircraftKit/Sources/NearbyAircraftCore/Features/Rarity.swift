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
    /// A historic aircraft, or a type of which only a few exist.
    case rareType
    /// The spotter log contains the type for the first time.
    case newType

    public static func < (left: Rarity, right: Rarity) -> Bool { left.rawValue < right.rawValue }

    fileprivate static let rareTypes: Set<ShortCode> = [
        // Historic military aircraft.
        "P51", "P38", "P40", "P47", "B17", "B25", "B29", "SPIT", "HURI", "CORS", "T28", "L39", "T33", "F86", "F104",
        "A4", "F5",
        // Historic airliners.
        "DC3", "DC6", "DC7", "CONI",
        // Aircraft of which only a few exist.
        "A124", "BLCF", "A3ST", "A337", "U2", "WB57",
        // Airships and balloons.
        "SHIP", "BALL",
    ]
}

extension Track {
    /// Returns `nil` for an ordinary aircraft.
    ///
    /// - Parameter newTypes: See ``SpotterLog/Day/newTypes``.
    public func rarity(newTypes: Set<ShortCode> = []) -> Rarity? {
        switch squawk {
        case .emergency: return .emergency
        case .hijacking: return .hijacking
        case .radioFailure: return .radioFailure
        default: break
        }
        let name = callsign.isEmpty ? registration : callsign
        // NASA also flies fighters.
        if name.hasPrefix("NASA") || name.hasPrefix("NOAA") { return .research }
        if isMilitary { return .military }
        if name.hasPrefix("BOE"), name.isDigit(at: 3) { return .testFlight }
        // The types of MiG fighters are `MG15`, `MG29` and so on.
        let isMiG = type.hasPrefix("MG") && type.isDigit(at: 2) && type.isDigit(at: 3)
        if isMiG || Rarity.rareTypes.contains(type) { return .rareType }
        return newTypes.contains(type) ? .newType : nil
    }
}
