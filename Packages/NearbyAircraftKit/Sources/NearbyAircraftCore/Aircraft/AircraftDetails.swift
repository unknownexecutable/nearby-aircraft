import Foundation

/// What an aircraft register says about an aircraft.
public struct AircraftDetails: Sendable, Hashable {
    /// The manufacturer and model, such as `BOEING 737-700`.
    public let model: String
    /// The airline or the public service that flies the aircraft. Empty if the owner is, or might be, a private person.
    public let `operator`: String
    /// The year of manufacture.
    public let year: String

    /// - Parameters:
    ///   - owner: The owner in the register, who can be a private person.
    ///   - callsign: The callsign of the current flight. It helps to tell airlines from private owners.
    ///   - isRestricted: Whether the owner has asked to limit the display of its flights.
    init(model: String, owner: String, year: String, callsign: ShortCode = .empty, isRestricted: Bool = false) {
        self.model = Self.normalized(model, maximumLength: 30)
        self.year = String(year.prefix(4))
        let owner = isRestricted ? "" : Self.normalized(owner, maximumLength: 40)
        self.operator = Self.isPublicOperator(owner, callsign) ? owner : ""
    }

    /// Converts a name to uppercase letters, digits and a few punctuation marks, without any text in parentheses.
    static func normalized(_ name: String, maximumLength: Int) -> String {
        let name = name.contains("(") ? name.replacing(/\(.*?\)/, with: "") : name
        let words = name.uppercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber || ".,/-".contains($0))) }
        return String(words.joined(separator: " ").prefix(maximumLength)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: Privacy

    private static let publicServiceWords: Set<String> = [
        "DEPT", "DEPARTMENT", "CITY", "COUNTY", "STATE", "POLICE", "SHERIFF", "PATROL", "LAPD", "NYPD", "FIRE",
        "RESCUE",
        "AMBULANCE", "US", "NASA", "NAVY", "ARMY", "UNIVERSITY", "COLLEGE", "SCHOOL", "ACADEMY", "HOSPITAL", "AIRLINE",
        "AIRLINES", "AIRWAYS", "HELICOPTER",
        "HELICOPTERS",
    ]
    private static let publicServicePhrases = ["UNITED STATES", "AIR FORCE", "COAST GUARD", "AIR LINES"]

    /// Whether a name belongs to an airline, to a company that flies for the public, or to a public service.
    private static func isPublicOperator(_ owner: String, _ callsign: ShortCode) -> Bool {
        let words = words(in: owner)

        // A bank or a trust owns aircraft only on paper. Behind it can be anyone.
        if words.contains(where: { $0.hasSuffix("BANK") && $0 != "BURBANK" || $0.hasPrefix("TRUST") }) { return false }
        if !publicServiceWords.isDisjoint(with: words) { return true }
        if publicServicePhrases.contains(where: owner.contains) { return true }

        guard callsign.isAirlineCallsign else { return false }
        let code = callsign.prefix(3)
        // NetJets and Flexjet sell shares in their aircraft, so the owner can be a private person.
        if Airlines.telephonyName(of: code) != nil, code != "EJA", code != "LXJ" { return true }
        // The other codes also belong to charities and to companies that fly for private owners.
        guard let airline = Atlas.bundled.airline(icao: code) else { return false }
        let airlineWords = self.words(in: normalized(airline.name, maximumLength: 40))
        return !airlineWords.isEmpty && words.starts(with: airlineWords)
    }

    private static func words(in name: String) -> [String] {
        name.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
