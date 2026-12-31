import Foundation

extension Atlas {
    public struct Airline: Sendable, Hashable, Identifiable {
        /// The code at the beginning of its callsigns, such as `UAL`.
        public let icao: ShortCode
        /// The code in its flight numbers, such as `UA`. Empty if there is none.
        public let iata: ShortCode
        public let name: String

        public var id: ShortCode { icao }
        /// How controllers call it, such as `SPEEDBIRD`. `nil` if the app does not know it.
        public var radioName: String? { Airlines.telephonyName(of: icao) }

        static let columns = "icao, iata, name"

        init(_ row: SQLiteConnection.Row) {
            icao = ShortCode(row.text(0))
            iata = ShortCode(row.text(1))
            name = row.text(2)
        }
    }

    public struct City: Sendable, Hashable, Identifiable {
        /// The most important cities have the smallest numbers. They change with every version of the atlas.
        public let id: Int
        public let name: String
        /// The two-letter ISO code. Empty in disputed areas.
        public let country: String
        public let coordinate: Coordinate

        static let columns = "id, name, country, latitude, longitude"

        init(_ row: SQLiteConnection.Row) {
            id = row.integer(0)
            name = row.text(1)
            country = row.text(2)
            coordinate = Coordinate(clampingLatitude: row.real(3), longitude: row.real(4))
        }
    }

    public func airline(icao: ShortCode) -> Airline? {
        query("SELECT \(Airline.columns) FROM airline WHERE icao = ?", [.text(icao.string)], row: Airline.init).first
    }

    /// Returns the airlines with a two-character code. These codes are not unique.
    func airlines(iata: ShortCode) -> [Airline] {
        query("SELECT \(Airline.columns) FROM airline WHERE iata = ?", [.text(iata.string)], row: Airline.init)
    }

    /// Returns the cities in an area, the most important ones first.
    func cities(in box: BoundingBox, limit: Int) -> [City] {
        query(
            "SELECT \(City.columns) FROM city WHERE \(BoundingBox.containsLocation) ORDER BY id LIMIT ?",
            box.parameters + [.integer(limit)],
            row: City.init
        )
    }

    /// Returns the closest city within about 25 miles.
    package func city(near place: Coordinate) -> City? {
        cities(in: BoundingBox(around: place, radius: 25), limit: 100)
            .min { place.distance(to: $0.coordinate) < place.distance(to: $1.coordinate) }
    }

    /// Returns the cities around a place, the most important one first.
    package func cities(around place: Coordinate, radius: NauticalMiles) -> [City] {
        cities(in: BoundingBox(around: place, radius: radius), limit: 100)
            .filter { place.distance(to: $0.coordinate) < radius }
    }

    // MARK: Search

    /// How something matches a typed text.
    struct Match: Sendable {
        enum Quality: Int, Sendable {
            case code
            /// A name contains the text as whole words.
            case phrase
            /// A name contains the text, but the last word is not complete yet.
            case startOfPhrase
            /// Words of the names start with the typed words.
            case words
        }

        let quality: Quality
        /// Whether a name starts with the text.
        let isStart: Bool
    }

    /// Returns the most important airports first. Of equally important ones, those in the region of the user come first.
    func airports(
        matching query: SearchQuery,
        near location: Coordinate?,
        limit: Int
    ) -> [(airport: Airport, match: Match)] {
        let found = matches(for: query, in: .airports, limit: 200) { (airport: Airport($0), match: $1) }
        func rank(_ found: (airport: Airport, match: Match)) -> (Int, Int, Int, Int) {
            let (airport, match) = found
            let isInRegion = location.map { $0.distance(to: airport.coordinate) < 300 } ?? false
            return (
                match.quality.rawValue,
                airport.kind.rawValue,
                airport.hasScheduledService ? 0 : 1,
                isInRegion ? 0 : 1
            )
        }
        return Array(found.sorted { rank($0) < rank($1) }.prefix(limit))
    }

    func airlines(matching query: SearchQuery, limit: Int) -> [(airline: Airline, match: Match)] {
        matches(for: query, in: .airlines, limit: limit) { (Airline($0), $1) }
    }

    func cities(matching query: SearchQuery, limit: Int) -> [(city: City, match: Match)] {
        matches(for: query, in: .cities, limit: limit) { (City($0), $1) }
    }

    /// A table with a column `search_text`. It contains all usual spellings of the names in capital letters, such as
    /// `| ST LOUIS | SAINT LOUIS `.
    private struct SearchTable {
        let name: String
        let columns: String
        /// The columns with codes.
        let codes: [String]
        let order: String

        static let airports = Self(
            name: "airport",
            columns: Airport.columns,
            codes: ["iata", "icao"],
            order: "quality, kind, has_scheduled_service DESC, id"
        )
        /// An airline that sells tickets is more likely to be meant.
        static let airlines = Self(
            name: "airline",
            columns: Airline.columns,
            codes: ["icao", "iata"],
            order: "quality > 0, is_start DESC, iata = '', name"
        )
        static let cities = Self(
            name: "city",
            columns: City.columns,
            codes: [],
            order: "is_start DESC, quality, id"
        )
    }

    private func matches<Element: Sendable>(
        for query: SearchQuery,
        in table: SearchTable,
        limit: Int,
        _ element: @Sendable (SQLiteConnection.Row, Match) -> Element
    ) -> [Element] {
        guard !query.isEmpty else { return [] }
        // The words consist of letters and digits, so they contain no wildcards.
        let text = query.words.joined(separator: " ")
        // Some people write `jet blue`.
        let compound = query.words.joined()
        let patterns =
            ["% \(text) %", "% \(text)%", "%| \(text)%", "% \(compound)%", "%| \(compound)%"]
            + query.words.map { "% \($0)%" }
        let hasCode = table.codes.isEmpty ? "FALSE" : table.codes.map { "\($0) = ?1" }.joined(separator: " OR ")
        let hasWords = query.words.indices.map { "search_text LIKE ?\($0 + 7)" }.joined(separator: " AND ")
        return self.query(
            """
            SELECT \(table.columns),
                CASE WHEN \(hasCode) THEN 0 WHEN search_text LIKE ?2 THEN 1 WHEN search_text LIKE ?3 THEN 2 ELSE 3 END
                    AS quality,
                search_text LIKE ?4 OR search_text LIKE ?6 AS is_start
            FROM \(table.name) WHERE \(hasCode) OR search_text LIKE ?5 OR \(hasWords)
            ORDER BY \(table.order) LIMIT \(limit)
            """,
            // No code consists of a hyphen.
            ([query.code?.string ?? "-"] + patterns).map { .text($0) }
        ) { row in
            let quality = Match.Quality(rawValue: row.integer(row.columnCount - 2)) ?? .words
            return element(row, Match(quality: quality, isStart: row.integer(row.columnCount - 1) != 0))
        }
    }
}
