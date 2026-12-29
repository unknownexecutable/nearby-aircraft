/// Finds flights, aircraft, airlines, types, airports and cities while the user is typing.
struct TrafficSearch {
    /// The best results are first. Equal ranks keep the order in which they were found.
    private enum Rank: Int {
        case exactAircraft
        case airportCode
        case airlineCode
        case typeCode
        case callsignStart
        case registrationStart
        case squawk
        case majorAirport
        case majorAirline
        case airportName
        case airlineName
        case cityName
        case typeName
        case addressStart
        case operatorName
        case airportNameWord
        case airlineNameWord
        case cityNameWord
    }

    private typealias RankedResult = (rank: Rank, result: SearchResult)

    private let query: SearchQuery
    /// The callsigns and registrations that the user can mean.
    private let identifiers: [ShortCode]
    private let snapshot: TrackSnapshot
    private let time: Timestamp
    private let location: Coordinate?

    /// - Parameter location: Among equally good results, the closest one is first.
    init(for text: String, in snapshot: TrackSnapshot, at time: Timestamp, near location: Coordinate?) {
        query = SearchQuery(text)
        identifiers = FlightIdentifier.candidates(for: text)
        self.snapshot = snapshot
        self.time = time
        self.location = location
    }

    var results: [SearchResult] {
        guard !query.isEmpty else { return [] }
        return (aircraft + types + airports + airlines + cities).sorted { $0.rank.rawValue < $1.rank.rawValue }.map(
            \.result
        )
    }

    /// Returns the queries with which the servers can find an aircraft anywhere in the world, the most promising one first.
    static func worldwideQueries(for text: String) -> [FeedQuery] {
        var queries = FeedQuery.named(Array(FlightIdentifier.candidates(for: text).prefix(8)))
        if let code = SearchQuery(text).code?.string {
            if let address = AircraftAddress(code) { queries.append(.address(address)) }
            if let squawk = Squawk(code) { queries.append(.squawk(squawk)) }
        }
        return queries
    }

    // MARK: Aircraft

    private var aircraft: [RankedResult] {
        let matches = snapshot.tracks.values.compactMap {
            track -> (rank: Rank, distance: NauticalMiles, track: Track)? in
            guard let rank = rank(of: track) else { return nil }
            return (rank, location?.distance(to: track.position(at: time)) ?? 0, track)
        }
        return matches.sorted {
            ($0.rank.rawValue, $0.distance, $0.track.address) < ($1.rank.rawValue, $1.distance, $1.track.address)
        }.prefix(25).map { ($0.rank, .aircraft($0.track)) }
    }

    private func rank(of track: Track) -> Rank? {
        if identifiers.contains(track.callsign) || identifiers.contains(track.registration) { return .exactAircraft }
        // A single letter is the beginning of thousands of names.
        if let code = query.code, code.count > 1 {
            // Most people leave out the hyphens.
            let registration = track.registration.string.filter { $0.isLetter || $0.isNumber }
            let address = track.address.isSynthetic ? "" : track.address.digits.uppercased()
            if registration == code.string || address == code.string { return .exactAircraft }
            if identifiers.contains(where: { track.callsign.hasPrefix($0) }) { return .callsignStart }
            if registration.hasPrefix(code.string) { return .registrationStart }
            if let squawk = track.squawk, squawk == Squawk(code.string) { return .squawk }
            if code.count > 3, address.hasPrefix(code.string) { return .addressStart }
        }
        if query.hasLongWord, let details = track.details, query.matches(details.operator) { return .operatorName }
        return nil
    }

    private var types: [RankedResult] {
        let tracks = snapshot.tracks.values.filter { track in
            if track.type.isEmpty { return false }
            if let code = query.code, code.count > 1, track.type.hasPrefix(code) { return true }
            return query.hasLongWord && query.matches(track.details?.model ?? "")
        }
        return Dictionary(grouping: tracks, by: \.type).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
            .prefix(5).map { type, tracks in
                // The servers spell a model in several ways. The name should not change with every update.
                let model = tracks.compactMap { $0.details?.model }.filter { !$0.isEmpty }.min() ?? ""
                return (
                    type == query.code ? .typeCode : .typeName, .type(type, model: model, aircraftCount: tracks.count)
                )
            }
    }

    // MARK: Atlas

    private var airports: [RankedResult] {
        Atlas.bundled.airports(matching: query, near: location, limit: 10).map { airport, match in
            let rank: Rank =
                if match.quality == .code {
                    .airportCode
                } else if match.isStart || match.quality == .phrase {
                    airport.kind == .large ? .majorAirport : .airportName
                } else {
                    .airportNameWord
                }
            return (rank, .airport(airport))
        }
    }

    private var airlines: [RankedResult] {
        let airlines = Atlas.bundled.airlines(matching: query, limit: 50).map { airline, match in
            let rank: Rank =
                if match.quality == .code {
                    .airlineCode
                } else if match.isStart {
                    airline.iata.isEmpty ? .airlineName : .majorAirline
                } else {
                    .airlineNameWord
                }
            return (rank: rank, airline: airline)
        }
        guard !airlines.isEmpty else { return [] }
        let aircraftCounts = snapshot.tracks.values.reduce(into: [:] as [ShortCode: Int]) { counts, track in
            if track.callsign.isAirlineCallsign { counts[track.callsign.prefix(3), default: 0] += 1 }
        }
        // Many airlines with similar names no longer exist.
        func order(_ airline: (rank: Rank, airline: Atlas.Airline)) -> (Int, Int) {
            (airline.rank.rawValue, aircraftCounts[airline.airline.icao] == nil ? 1 : 0)
        }
        return airlines.sorted { order($0) < order($1) }.prefix(5).map { rank, airline in
            (rank, .airline(airline, aircraftCount: aircraftCounts[airline.icao] ?? 0))
        }
    }

    private var cities: [RankedResult] {
        // One or two letters are the beginning of hundreds of cities.
        guard query.hasLongWord else { return [] }
        return Atlas.bundled.cities(matching: query, limit: 4).map { city, match in
            (match.isStart || match.quality == .phrase ? .cityName : .cityNameWord, .city(city))
        }
    }
}
