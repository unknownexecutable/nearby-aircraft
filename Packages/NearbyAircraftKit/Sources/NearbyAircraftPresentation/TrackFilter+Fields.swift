import NearbyAircraftCore

// The conditions of a filter in the form in which the user enters them.

extension TrackFilter {
    public subscript(includes group: AircraftGroup) -> Bool {
        get { groups.contains(group) }
        set { if newValue { groups.insert(group) } else { groups.remove(group) } }
    }

    public var typeNames: [String] {
        get { types.map(\.text) }
        set { types = newValue.map { NamePattern($0) } }
    }

    /// Callsigns or registrations.
    public var flightNames: [String] {
        get { names.map(\.text) }
        set { names = newValue.map { NamePattern($0) } }
    }

    public var airlineCodes: [String] {
        get { airlines.map(\.string).sorted() }
        set { airlines = Set(newValue.map { ShortCode($0) }) }
    }

    public var countryCodes: [String] {
        get { countries.sorted() }
        set { countries = Set(newValue) }
    }
}
