/// Something that matches a typed text.
public enum SearchResult: Sendable, Identifiable {
    case aircraft(Track)
    case airport(Atlas.Airport)
    /// `aircraftCount` is the number of its aircraft that are currently received.
    case airline(Atlas.Airline, aircraftCount: Int)
    case type(ShortCode, model: String, aircraftCount: Int)
    case city(Atlas.City)

    public var id: String {
        switch self {
        case .aircraft(let track): "aircraft/\(track.address)"
        case .airport(let airport): "airport/\(airport.id)"
        case .airline(let airline, _): "airline/\(airline.icao)"
        case .type(let type, _, _): "type/\(type)"
        case .city(let city): "city/\(city.id)"
        }
    }
}
