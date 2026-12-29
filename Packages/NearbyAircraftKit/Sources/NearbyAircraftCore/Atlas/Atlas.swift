import Foundation
import Synchronization

/// Airports, airlines, aircraft types, cities, coasts and borders, which are available without a network connection.
///
/// `Tools/atlas/make_atlas.py` creates the database from sources in the public domain.
public final class Atlas: Sendable {
    public static let bundled = Atlas()

    private let connection: Mutex<SQLiteConnection>
    let aircraftTypes: [ShortCode: AircraftType]
    private let addressBlocks: [(addresses: ClosedRange<Int>, country: String)]

    private init() {
        guard let url = Bundle.module.url(forResource: "world", withExtension: "sqlite") else {
            preconditionFailure("The atlas is missing in the app.")
        }
        do {
            let connection = try SQLiteConnection(url.path(percentEncoded: false), .readOnly)
            aircraftTypes = Dictionary(
                uniqueKeysWithValues: try connection.query("SELECT code, airframe, is_military FROM aircraft_type") {
                    guard let airframe = Airframe(rawValue: $0.text(1)) else {
                        preconditionFailure("The atlas contains the unknown airframe \($0.text(1)).")
                    }
                    return (ShortCode($0.text(0)), AircraftType(airframe: airframe, isMilitary: $0.integer(2) != 0))
                }
            )
            // A block can contain smaller blocks, which are more precise and have to be found first.
            addressBlocks = try connection.query(
                "SELECT first, last, country FROM address_block ORDER BY last - first"
            ) { ($0.integer(0)...$0.integer(1), $0.text(2)) }
            self.connection = Mutex(connection)
        } catch {
            preconditionFailure("The atlas cannot be opened: \(error)")
        }
    }

    func query<Element: Sendable>(
        _ sql: String,
        _ parameters: [SQLiteConnection.Value] = [],
        row: @Sendable (SQLiteConnection.Row) -> Element
    ) -> [Element] {
        do {
            return try connection.withLock { try $0.query(sql, parameters, row: row) }
        } catch {
            // iOS verifies the files of an app, so this can only be a mistake in the SQL.
            preconditionFailure("The atlas cannot be read: \(error)")
        }
    }

    /// Whether only armed forces fly aircraft of a type.
    func isMilitary(_ type: ShortCode) -> Bool { aircraftTypes[type]?.isMilitary ?? false }

    /// Returns the two-letter code of the country that has assigned an address.
    public func country(of address: AircraftAddress) -> String? {
        guard !address.isSynthetic else { return nil }
        return addressBlocks.first { $0.addresses.contains(Int(address.rawValue)) }?.country
    }
}

extension BoundingBox {
    /// The longitudes from west to east. A box that crosses the antimeridian has two ranges, any other one the same range twice.
    private var longitudes: [Degrees] {
        let east = west + width
        return east > 180 ? [west, 180, -180, east - 360] : [west, east, west, east]
    }

    /// A condition for rows with a `latitude` and a `longitude`. It needs the ``parameters``.
    static let containsLocation =
        "latitude BETWEEN ? AND ? AND (longitude BETWEEN ? AND ? OR longitude BETWEEN ? AND ?)"

    /// A condition for rows with a bounding box of their own. It needs the ``parameters``.
    static let intersectsBox =
        "north >= ? AND south <= ? AND (east >= ? AND west <= ? OR east >= ? AND west <= ?)"

    var parameters: [SQLiteConnection.Value] { ([south, north] + longitudes).map { .real($0) } }
}
