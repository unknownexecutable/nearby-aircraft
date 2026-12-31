import Foundation

/// How many aircraft the user has seen each day, the lowest and the fastest one, and every type ever seen.
public actor SpotterLog {
    public struct Extreme: Sendable, Hashable {
        /// The name of the aircraft.
        public let name: String
        /// Empty if it is unknown.
        public let type: ShortCode
        public let value: Double
    }

    public struct Day: Sendable, Hashable {
        public var aircraftCount = 0
        public var militaryCount = 0
        /// In feet, within 3 miles of the user.
        public var lowest: Extreme?
        /// In knots.
        public var fastest: Extreme?
        /// All types of the day.
        package var types: [ShortCode] = []
        /// The types that the log contains for the first time. Empty on its first day, when every type is new.
        public var newTypes: [ShortCode] = []
    }

    public struct TypeCount: Sendable, Hashable, Identifiable {
        public let type: ShortCode
        /// An aircraft counts once per day.
        public let count: Int

        public var id: ShortCode { type }
    }

    struct Sighting: Sendable, Equatable {
        var name: String
        var type: ShortCode
        var isMilitary: Bool
        var lowestAltitude: Feet?
        var highestSpeed: Knots
    }

    package nonisolated let today = AsyncCurrentValue(Day())

    private let database: Database
    private let environment: CoreEnvironment
    /// In the form `2026-12-27`.
    private var day = ""
    /// What has been seen since the start of the process or of the day.
    private var sightings: [AircraftAddress: Sighting] = [:]
    private var unwritten: Set<AircraftAddress> = []

    /// The sightings of the last days, and the number of older ones of each type.
    static let schema = """
        CREATE TABLE sighting(
            day TEXT,
            address INTEGER,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            is_military INTEGER NOT NULL,
            lowest_altitude REAL,
            highest_speed REAL NOT NULL,
            PRIMARY KEY (day, address)
        ) WITHOUT ROWID;
        CREATE INDEX sighting_type ON sighting(type, day);
        CREATE TABLE type_count(type TEXT PRIMARY KEY, count INTEGER NOT NULL) WITHOUT ROWID;
        """

    init(database: Database, environment: CoreEnvironment) {
        self.database = database
        self.environment = environment
    }

    /// The types with the most aircraft are first.
    public func types() async throws -> [TypeCount] {
        try await database.read { connection in
            try connection.query(
                """
                SELECT type, sum(count) FROM (
                    SELECT type, count FROM type_count UNION ALL SELECT type, count(*) FROM sighting GROUP BY type
                ) WHERE type <> '' GROUP BY type ORDER BY sum(count) DESC, type
                """
            ) { TypeCount(type: ShortCode($0.text(0)), count: $0.integer(1)) }
        }
    }

    // MARK: Recording

    /// Publishes what has been recorded today, before the first scene.
    func load() async { await record([:], on: currentDay) }

    private var currentDay: String {
        environment.clock.date.formatted(Date.ISO8601FormatStyle(timeZone: environment.timeZone).year().month().day())
    }

    func record(_ scene: SkyScene) async {
        var seen: [AircraftAddress: Sighting] = [:]
        for flight in scene.flights where flight.track.countsAsSighting(at: scene.timestamp) {
            let track = flight.track
            guard let distance = flight.trajectory.point(at: scene.timestamp)?.position.distance,
                distance <= scene.area.radius
            else { continue }
            var sighting = Sighting(
                name: track.name,
                type: track.type,
                isMilitary: track.isMilitary,
                highestSpeed: track.groundSpeed.rounded()
            )
            // At an airport by the sea, landing aircraft report an altitude of zero or less.
            if distance < 3, let altitude = track.altitude.feet, altitude > 0 { sighting.lowestAltitude = altitude }
            seen[track.address] = sighting
        }
        await record(seen, on: currentDay)
    }

    func record(_ seen: [AircraftAddress: Sighting], on day: String) async {
        let (oldDay, isNewDay) = (self.day, day != self.day)
        if isNewDay {
            let remaining = takeUnwrittenSightings()
            (self.day, sightings) = (day, [:])
            if !remaining.isEmpty { await write(remaining, on: oldDay) }
        }
        for (address, new) in seen {
            let merged = sightings[address]?.merged(with: new) ?? new
            guard merged != sightings[address] else { continue }
            sightings[address] = merged
            unwritten.insert(address)
        }
        if isNewDay || !unwritten.isEmpty { await write(takeUnwrittenSightings(), on: day) }
    }

    private func takeUnwrittenSightings() -> [AircraftAddress: Sighting] {
        defer { unwritten = [] }
        return sightings.filter { unwritten.contains($0.key) }
    }

    private func write(_ changed: [AircraftAddress: Sighting], on day: String) async {
        do {
            let summary = try await database.write { connection in
                try connection.condenseSightings(before: day)
                for (address, sighting) in changed { try connection.insert(sighting, of: address, on: day) }
                return try connection.summary(of: day)
            }
            if day == self.day { today.sendIfChanged(summary) }
        } catch {
            environment.logError("The spotter log cannot be written: \(error)")
            // The next attempt includes them.
            if day == self.day { unwritten.formUnion(changed.keys) }
        }
    }
}

extension SpotterLog.Sighting {
    fileprivate func merged(with new: Self) -> Self {
        Self(
            name: new.name,
            type: new.type.isEmpty ? type : new.type,
            isMilitary: isMilitary || new.isMilitary,
            lowestAltitude: [lowestAltitude, new.lowestAltitude].compactMap(\.self).min(),
            highestSpeed: max(highestSpeed, new.highestSpeed)
        )
    }
}

extension Track {
    /// Whether the aircraft is really there and in the air.
    func countsAsSighting(at time: Timestamp) -> Bool {
        // Slower aircraft are most likely on the ground without reporting it.
        isCurrent(at: time) && !address.isSynthetic && !altitude.isGround && groundSpeed >= 40
    }
}

extension SQLiteConnection {
    /// Keeps only the types of older sightings. Otherwise the log, of which there is a daily backup, would grow forever.
    ///
    /// The previous day remains, because the date changes back when the user flies to the west.
    fileprivate func condenseSightings(before day: String) throws {
        let isOld = "day < date(?, '-1 day')"
        try execute(
            """
            INSERT INTO type_count SELECT type, count(*) FROM sighting WHERE \(isOld) GROUP BY type
            ON CONFLICT DO UPDATE SET count = count + excluded.count
            """,
            [.text(day)]
        )
        try execute("DELETE FROM sighting WHERE \(isOld)", [.text(day)])
    }

    fileprivate func insert(_ sighting: SpotterLog.Sighting, of address: AircraftAddress, on day: String) throws {
        // The widget extension or an earlier launch may have seen the aircraft as well.
        try execute(
            """
            INSERT INTO sighting VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO UPDATE SET
                name = excluded.name,
                type = iif(excluded.type = '', type, excluded.type),
                is_military = max(is_military, excluded.is_military),
                lowest_altitude = min(
                    ifnull(lowest_altitude, excluded.lowest_altitude),
                    ifnull(excluded.lowest_altitude, lowest_altitude)
                ),
                highest_speed = max(highest_speed, excluded.highest_speed)
            """,
            [
                .text(day), .integer(Int(address.rawValue)), .text(sighting.name), .text(sighting.type.string),
                .integer(sighting.isMilitary ? 1 : 0), sighting.lowestAltitude.map { .real($0) } ?? .null,
                .real(sighting.highestSpeed),
            ]
        )
    }

    fileprivate func summary(of day: String) throws -> SpotterLog.Day {
        var summary = SpotterLog.Day()
        let parameter = [Value.text(day)]
        let counts = "SELECT count(*), sum(is_military) FROM sighting WHERE day = ?"
        for (count, militaryCount) in try query(counts, parameter, row: { ($0.integer(0), $0.integer(1)) }) {
            (summary.aircraftCount, summary.militaryCount) = (count, militaryCount)
        }
        func extreme(_ column: String, _ order: String) throws -> SpotterLog.Extreme? {
            try query(
                """
                SELECT name, type, \(column) FROM sighting WHERE day = ? AND \(column) IS NOT NULL
                ORDER BY \(column) \(order), address LIMIT 1
                """,
                parameter
            ) { SpotterLog.Extreme(name: $0.text(0), type: ShortCode($0.text(1)), value: $0.real(2)) }.first
        }
        summary.lowest = try extreme("lowest_altitude", "ASC")
        summary.fastest = try extreme("highest_speed", "DESC")
        summary.types = try query(
            "SELECT DISTINCT type FROM sighting WHERE day = ? AND type <> '' ORDER BY type",
            parameter
        ) { ShortCode($0.text(0)) }
        summary.newTypes = try query(
            """
            SELECT DISTINCT type FROM sighting AS new
            WHERE day = ?1 AND type <> ''
                AND type NOT IN (SELECT type FROM type_count)
                AND NOT EXISTS (SELECT 1 FROM sighting WHERE type = new.type AND day < ?1)
                AND (EXISTS (SELECT 1 FROM type_count) OR EXISTS (SELECT 1 FROM sighting WHERE day < ?1))
            ORDER BY type
            """,
            parameter
        ) { ShortCode($0.text(0)) }
        return summary
    }
}
