/// A rule for alerts that the user can add with a tap. The app gives it a name.
public enum AlertSuggestion: Sendable, CaseIterable {
    case emergencies
    case military
    /// The largest aircraft that there are.
    case giants
    /// So low and close that the user hears them.
    case lowHelicopters

    static let giantTypes: [NamePattern] = ["A388", "B74*", "A124", "C5M", "A3ST", "A337"]

    public func rule(named name: String) -> AlertRule {
        var filter = TrackFilter()
        var distance: NauticalMiles?
        switch self {
        case .emergencies: filter.isInDistress = true
        case .military: (filter.groups, distance) = ([.military], 25)
        case .giants: (filter.types, distance) = (Self.giantTypes, 25)
        case .lowHelicopters: (filter.groups, filter.maximumAltitude, distance) = ([.helicopters], 1500, 3)
        }
        return AlertRule(name: name, filter: filter, maximumDistance: distance)
    }

    /// Returns those that the user does not have yet, no matter how they have called them.
    public static func missing(in rules: [AlertRule]) -> [Self] {
        allCases.filter { suggestion in
            let suggested = suggestion.rule(named: "")
            return !rules.contains {
                $0.filter == suggested.filter && $0.maximumDistance == suggested.maximumDistance
            }
        }
    }
}
