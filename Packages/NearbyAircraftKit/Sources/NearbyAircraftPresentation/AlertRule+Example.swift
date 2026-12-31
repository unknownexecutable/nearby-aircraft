import NearbyAircraftCore

extension AircraftGroup {
    /// A typical type of the group, for its picture.
    public var exampleType: ShortCode {
        switch self {
        case .airliners: "A320"
        case .businessJets: "GLF6"
        case .lightAircraft: "C172"
        case .helicopters: "EC35"
        case .military: "F16"
        }
    }
}

extension AlertRule {
    /// A type that matches the rule, for its picture.
    public var exampleType: ShortCode? {
        if let pattern = filter.types.first {
            return Atlas.bundled.aircraftTypes.keys.filter(pattern.matches).min { $0.string < $1.string }
        }
        return AircraftGroup.allCases.first(where: filter.groups.contains)?.exampleType
    }
}
