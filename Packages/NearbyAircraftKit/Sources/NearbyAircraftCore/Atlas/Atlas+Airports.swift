import Foundation

extension Atlas {
    public struct Airport: Sendable, Hashable, Identifiable {
        public enum Kind: Int, Sendable {
            case large
            case medium
            case small
            case seaplaneBase
            case heliport
        }

        /// The most important airports have the smallest numbers. They change with every version of the atlas.
        public let id: Int
        /// The code that pilots use, such as `KLAX`. Small airports have a national code instead.
        public let icao: ShortCode
        /// The code that passengers know, such as `LAX`. Empty if there is none.
        public let iata: ShortCode
        public let name: String
        public let city: String
        /// The two-letter ISO code.
        public let country: String
        public let coordinate: Coordinate
        public let elevation: Feet
        public let kind: Kind
        let hasScheduledService: Bool

        /// The code to display.
        public var code: ShortCode { iata.isEmpty ? icao : iata }

        static let columns = """
            airport.id, icao, iata, name, city, country, latitude, longitude, elevation, kind, has_scheduled_service
            """

        init(_ row: SQLiteConnection.Row) {
            id = row.integer(0)
            icao = ShortCode(row.text(1))
            iata = ShortCode(row.text(2))
            name = row.text(3)
            city = row.text(4)
            country = row.text(5)
            coordinate = Coordinate(clampingLatitude: row.real(6), longitude: row.real(7))
            elevation = row.real(8)
            kind = Kind(rawValue: row.integer(9)) ?? .small
            hasScheduledService = row.integer(10) != 0
        }

        public struct Runway: Sendable, Hashable, Identifiable {
            public enum Surface: Int, Sendable {
                case unknown
                case paved
                case unpaved
                case water
            }

            /// Both directions, such as `10L/28R`.
            public let id: String
            /// `nil` if unknown, like the width.
            public let length: Feet?
            public let width: Feet?
            public let surface: Surface
            public let isLighted: Bool
        }
    }

    /// Returns the airport with an IATA or ICAO code.
    public func airport(_ code: ShortCode) -> Airport? {
        guard !code.isEmpty else { return nil }
        // The IATA code of an airport can be the national code of a small one.
        return query(
            "SELECT \(Airport.columns) FROM airport WHERE iata = ?1 OR icao = ?1 ORDER BY iata = ?1 DESC, id LIMIT 1",
            [.text(code.string)],
            row: Airport.init
        ).first
    }

    /// Returns the airports in an area, the most important ones first.
    func airports(in box: BoundingBox, atLeast kind: Airport.Kind, limit: Int) -> [Airport] {
        query(
            """
            SELECT \(Airport.columns) FROM airport
            WHERE \(BoundingBox.containsLocation) AND kind <= ? ORDER BY id LIMIT ?
            """,
            box.parameters + [.integer(kind.rawValue), .integer(limit)],
            row: Airport.init
        )
    }

    /// Returns the airports around a place that airlines use, the most important ones first.
    package func airports(around place: Coordinate, radius: NauticalMiles) -> [Airport] {
        airports(in: BoundingBox(around: place, radius: radius), atLeast: .medium, limit: 12)
    }

    /// Returns the runways of an airport, the longest ones first.
    public func runways(of airport: Airport) -> [Airport.Runway] {
        query(
            """
            SELECT designator1 || '/' || designator2, length, width, surface, is_lighted FROM runway
            WHERE airport = ? ORDER BY length DESC
            """,
            [.integer(airport.id)]
        ) { row in
            Airport.Runway(
                id: row.text(0),
                length: row.real(1) > 0 ? row.real(1) : nil,
                width: row.real(2) > 0 ? row.real(2) : nil,
                surface: Airport.Runway.Surface(rawValue: row.integer(3)) ?? .unknown,
                isLighted: row.integer(4) != 0
            )
        }
    }
}
