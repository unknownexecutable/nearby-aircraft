import Foundation

enum FeedQuery: Sendable, Hashable {
    /// All aircraft within a radius in nautical miles, up to 250.
    case around(CoarseCoordinate, radius: Int)
    /// All aircraft with one of these callsigns.
    case callsigns([ShortCode])
    case registrations([ShortCode])
    case address(AircraftAddress)
    case squawk(Squawk)
    /// All military aircraft worldwide.
    case military

    /// Returns the queries for all aircraft with one of these callsigns or registrations, the one with the first name first.
    static func named(_ names: [ShortCode]) -> [FeedQuery] {
        let names = names.filter(\.isName)
        // `EVAC21` is a callsign, but `ZM401` is painted on a military aircraft. Such a name can be both.
        let callsigns = names.filter { $0.isAirlineCallsign || !FlightIdentifier.isRegistration($0.string) }
        let registrations = names.filter { !$0.isAirlineCallsign }
        var queries: [FeedQuery] = []
        if !callsigns.isEmpty { queries.append(.callsigns(callsigns)) }
        if !registrations.isEmpty { queries.append(.registrations(registrations)) }
        return names.first == callsigns.first ? queries : queries.reversed()
    }

    /// The area that a response covers completely, or `nil` for a query about particular aircraft.
    var coverage: CoverageArea? {
        guard case .around(let center, let radius) = self else { return nil }
        return CoverageArea(center: center.coordinate, radius: Double(radius))
    }
}

/// A community feed with the positions of aircraft.
enum FeedProvider: Sendable, CaseIterable {
    /// Open data. Allows 500 requests per day.
    case adsbLol
    /// Free for personal, non-commercial use. Allows one request per second.
    case adsbFi

    var policy: RequestPolicy {
        // A second request can be faster on its way to the server than the first one, so an interval of 1 is too short.
        switch self {
        case .adsbLol: RequestPolicy(server: "adsb.lol", minimumInterval: 1.3, dailyQuota: 500, timeout: 5)
        case .adsbFi: RequestPolicy(server: "adsb.fi", minimumInterval: 1.3, timeout: 5)
        }
    }

    /// Splits a query into those that the provider can answer. Returns an empty array if there are none.
    func parts(of query: FeedQuery) -> [FeedQuery] {
        switch (self, query) {
        // The documentation of adsb.fi mentions lists only for addresses.
        case (.adsbFi, .callsigns(let names)): names.map { .callsigns([$0]) }
        case (.adsbFi, .registrations(let names)): names.map { .registrations([$0]) }
        // The other provider has the same list without a quota.
        case (.adsbLol, .military): []
        default: [query]
        }
    }

    /// - Parameter query: One of the ``parts(of:)`` a query.
    func url(for query: FeedQuery) -> URL? {
        let base = URL(string: self == .adsbLol ? "https://api.adsb.lol/v2" : "https://opendata.adsb.fi/api")
        func list(_ names: [ShortCode]) -> String { names.map(\.string).joined(separator: ",") }
        let path =
            switch (self, query) {
            case (.adsbLol, .around(let center, let radius)):
                "point/\(center.latitudeText)/\(center.longitudeText)/\(radius)"
            case (.adsbLol, .callsigns(let names)): "callsign/\(list(names))"
            case (.adsbLol, .registrations(let names)): "reg/\(list(names))"
            case (.adsbLol, .address(let address)): "hex/\(address.digits)"
            case (.adsbLol, .squawk(let squawk)): "sqk/\(squawk)"
            case (.adsbLol, .military): "mil"
            case (.adsbFi, .around(let center, let radius)):
                "v3/lat/\(center.latitudeText)/lon/\(center.longitudeText)/dist/\(radius)"
            case (.adsbFi, .callsigns(let names)): "v2/callsign/\(list(names))"
            case (.adsbFi, .registrations(let names)): "v2/registration/\(list(names))"
            case (.adsbFi, .address(let address)): "v2/hex/\(address.digits)"
            case (.adsbFi, .squawk(let squawk)): "v2/sqk/\(squawk)"
            case (.adsbFi, .military): "v2/mil"
            }
        return base?.appending(path: path)
    }
}

extension ShortCode {
    /// Whether a feed can be searched for this as a callsign or a registration. Both contain a digit or a hyphen, and a word does
    /// not. Some air forces also use characters that the feeds do not support, such as in `54+01`.
    var isName: Bool {
        let string = string
        return string.contains { $0.isNumber || $0 == "-" } && !string.contains { $0 == "+" || $0 == "." }
    }
}

extension CoarseCoordinate {
    fileprivate var latitudeText: String { String(format: "%.2f", coordinate.latitude) }
    fileprivate var longitudeText: String { String(format: "%.2f", coordinate.longitude) }
}
