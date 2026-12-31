import NearbyAircraftCore

extension FollowedFlight {
    /// The name with that of the airline, such as `United Airlines 1234`. Siri would read each letter of `UAL1234`.
    public var fullName: String {
        guard let code = track?.airline, name.hasPrefix(code.string), let airline = Atlas.bundled.airline(icao: code)
        else {
            return name
        }
        return "\(airline.name) \(name.dropFirst(code.string.count))"
    }
}
