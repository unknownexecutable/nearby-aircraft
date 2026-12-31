/// What is known about a type of aircraft without a network connection.
public struct AircraftType: Sendable, Identifiable {
    /// How rare aircraft of a type are, from their number on an average day in the whole world.
    public enum Scarcity: Int, Sendable, Comparable, CaseIterable {
        case common
        case uncommon
        case rare
        case veryRare

        public static func < (left: Self, right: Self) -> Bool { left.rawValue < right.rawValue }
    }

    /// The type designator of ICAO.
    public let code: ShortCode
    /// The manufacturer and the model, such as `Boeing 737-800`.
    public let name: String
    package let airframe: Airframe
    public let engineCount: Int
    /// Whether only armed forces fly it.
    let isMilitary: Bool
    /// How many different aircraft the stations of adsb.lol receive on an average day. Many military aircraft are not received.
    public let dailyCount: Double
    /// `nil` if it is the usual one of the airframe.
    package let shape: AircraftShape?
    /// Of each rotor. 0 if the type has none.
    package let bladeCount: Int

    public var id: ShortCode { code }

    /// Of all aircraft that are in the air on a day, 59 percent have a common type and one percent a very rare one.
    public var scarcity: Scarcity {
        switch dailyCount {
        case 300...: .common
        case 30...: .uncommon
        case 3...: .rare
        default: .veryRare
        }
    }

    static let columns = "code, name, airframe, engine_count, is_military, daily_count, shape, blade_count"

    init(_ row: SQLiteConnection.Row) {
        guard let airframe = Airframe(rawValue: row.text(2)) else {
            preconditionFailure("The atlas contains the unknown airframe \(row.text(2)).")
        }
        let shape = row.text(6)
        self.shape = AircraftShape(rawValue: shape)
        precondition(shape.isEmpty || self.shape != nil, "The atlas contains the unknown shape \(shape).")
        code = ShortCode(row.text(0))
        name = row.text(1)
        self.airframe = airframe
        engineCount = row.integer(3)
        isMilitary = row.integer(4) != 0
        dailyCount = row.real(5)
        bladeCount = row.integer(7)
    }
}

extension Atlas {
    /// Returns `nil` for a code that ICAO has not assigned.
    public func aircraftType(_ code: ShortCode) -> AircraftType? { aircraftTypes[code] }

    /// Returns the types with the words of a text in their names, or with this code. The most common one is first.
    package func aircraftTypes(matching text: String) -> [AircraftType] {
        let query = SearchQuery(text)
        return aircraftTypes.values.filter { $0.code == query.code || query.matches($0.name.uppercased()) }
            .sorted { ($1.dailyCount, $0.code) < ($0.dailyCount, $1.code) }
    }
}
