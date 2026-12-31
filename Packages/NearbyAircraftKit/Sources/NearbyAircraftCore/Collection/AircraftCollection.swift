import Foundation

/// Collects every type, every airline and every country whose aircraft have come into the area around the user.
public actor AircraftCollection {
    /// `nil` until they have been loaded.
    package nonisolated let contents = AsyncCurrentValue<CollectionContents?>(nil)

    private let database: Database
    private let environment: CoreEnvironment
    /// Aircraft of which everything is in the collection.
    private var knownAircraft: Set<AircraftAddress> = []

    /// If somebody observes a larger area, their collection does not grow faster.
    static let maximumDistance: NauticalMiles = 25
    /// After this time, an aircraft is on another flight.
    private static let meetingInterval: Seconds = 6 * 3600

    private static let contactColumns = """
        date REAL NOT NULL,
        address INTEGER NOT NULL,
        name TEXT NOT NULL,
        registration TEXT NOT NULL,
        distance REAL NOT NULL,
        altitude REAL
        """

    /// The type of a seen aircraft is empty if it is unknown. Its day is the one at the place of the user.
    static let schema = """
        CREATE TABLE card(type TEXT PRIMARY KEY, scarcity INTEGER NOT NULL, \(contactColumns)) WITHOUT ROWID;
        CREATE TABLE seen_aircraft(type TEXT NOT NULL, day INTEGER NOT NULL, \(contactColumns));
        CREATE INDEX seen_type ON seen_aircraft(type, date);
        CREATE INDEX seen_day ON seen_aircraft(day);
        CREATE TABLE collected_airline(code TEXT PRIMARY KEY, date REAL NOT NULL) WITHOUT ROWID;
        CREATE TABLE collected_country(code TEXT PRIMARY KEY, date REAL NOT NULL) WITHOUT ROWID;
        """

    init(database: Database, environment: CoreEnvironment) {
        self.database = database
        self.environment = environment
    }

    /// Publishes what is stored, before the first scene.
    package func load() async {
        guard contents.value == nil else { return }
        await update { _ in }
    }

    /// Adds what is new about the aircraft in a scene.
    func record(_ scene: SkyScene) async {
        guard let contents = contents.value else { return await load() }
        let date = environment.clock.date
        var additions: [Addition] = []
        for flight in scene.flights where flight.track.countsAsSighting(at: scene.timestamp) {
            let track = flight.track
            guard !knownAircraft.contains(track.address), let contact = flight.contact(at: scene.timestamp, on: date),
                contact.distance <= min(Self.maximumDistance, scene.area.radius)
            else { continue }
            let addition = Addition(track, contact, to: contents)
            if addition.isEmpty {
                // The first reports of an aircraft do not always contain its type and its callsign.
                if !track.type.isEmpty, !track.callsign.isEmpty { knownAircraft.insert(track.address) }
            } else {
                additions.append(addition)
            }
        }
        guard !additions.isEmpty else { return }
        await update { [additions] in for addition in additions { try $0.insert(addition) } }
    }

    /// Adds an aircraft that the user has seen. Returns the points for it.
    func addSighting(of track: Track, _ contact: AircraftCard.Contact) async throws -> Int {
        let day = LocalDay(contact.date, in: environment.timeZone)
        let (contents, points) = try await database.write { connection in
            let old = try connection.collectionContents()
            let addition = Addition(track, contact, to: old)
            try connection.insert(addition)
            try connection.insertSighting(of: addition.type?.code, on: day, contact)
            let new = try connection.collectionContents()
            return (new, new.points - old.points)
        }
        self.contents.send(contents)
        return points
    }

    /// Forgets that the user has seen an aircraft at that moment. If they have seen its type at another time, that remains.
    func removeSighting(_ contact: AircraftCard.Contact) async throws {
        let contents = try await database.write { connection in
            try connection.execute(
                "DELETE FROM seen_aircraft WHERE address = ? AND date = ?",
                [.integer(Int(contact.address.rawValue)), .real(contact.date.timeIntervalSince1970)]
            )
            return try connection.collectionContents()
        }
        self.contents.send(contents)
    }

    /// Forgets that the user has ever seen a type.
    func removeSightings(of type: ShortCode) async throws {
        let contents = try await database.write { connection in
            try connection.execute("DELETE FROM seen_aircraft WHERE type = ?", [.text(type.string)])
            return try connection.collectionContents()
        }
        self.contents.sendIfChanged(contents)
    }

    /// Returns when the user has last seen this very aircraft. The same flight does not count, so hours are in between.
    func lastSighting(of address: AircraftAddress, before date: Date) async throws -> Date? {
        let latestDate = date.timeIntervalSince1970 - Self.meetingInterval
        return try await database.read { connection in
            try connection.query(
                "SELECT date FROM seen_aircraft WHERE address = ? AND date < ? ORDER BY date DESC LIMIT 1",
                [.integer(Int(address.rawValue)), .real(latestDate)]
            ) { Date(timeIntervalSince1970: $0.real(0)) }.first
        }
    }

    func namesOfSeenAircraft(on day: LocalDay) async throws -> Set<String> {
        let names = try await database.read { connection in
            try connection.query("SELECT name FROM seen_aircraft WHERE day = ?", [.integer(day.number)]) { $0.text(0) }
        }
        return Set(names)
    }

    func storedContents() async throws -> CollectionContents { try await database.read { try $0.collectionContents() } }

    /// Adds what another device of the user has collected. If both know something, the earlier date counts.
    func merge(_ copy: CollectionCopy) async throws {
        let timeZone = environment.timeZone
        let contents = try await database.write { connection in
            try connection.merge(copy, in: timeZone)
            return try connection.collectionContents()
        }
        self.contents.sendIfChanged(contents)
    }

    private func update(_ change: @Sendable (SQLiteConnection) throws -> Void) async {
        do {
            let contents = try await database.write { connection in
                try change(connection)
                return try connection.collectionContents()
            }
            self.contents.sendIfChanged(contents)
        } catch {
            environment.logError("The collection cannot be updated: \(error)")
        }
    }
}

/// What an aircraft adds to the collection.
private struct Addition: Sendable {
    let contact: AircraftCard.Contact
    let type: AircraftType?
    let isNewType: Bool
    let airline: ShortCode?
    let country: ShortCode?

    init(_ track: Track, _ contact: AircraftCard.Contact, to contents: CollectionContents) {
        self.contact = contact
        let atlas = Atlas.bundled
        // Some aircraft report nonsense.
        type = atlas.aircraftType(track.type)
        isNewType = type.map { contents.cards[$0.code] == nil } ?? false
        airline = track.airline.flatMap { contents.airlines[$0] == nil ? $0 : nil }
        country = atlas.country(of: track.address).map { ShortCode($0) }.flatMap {
            contents.countries[$0] == nil ? $0 : nil
        }
    }

    var isEmpty: Bool { !isNewType && airline == nil && country == nil }
}

extension Track {
    /// The ICAO code of the airline, from the callsign, or `nil` for other aircraft.
    package var airline: ShortCode? {
        let callsign = callsign.string
        let (code, number) = (callsign.prefix(3), callsign.dropFirst(3))
        guard code.count == 3, code.allSatisfy(\.isLetter), number.first?.isNumber == true else { return nil }
        return Atlas.bundled.airline(icao: ShortCode(code))?.icao
    }
}

extension Flight {
    func contact(at time: Timestamp, on date: Date) -> AircraftCard.Contact? {
        guard let point = trajectory.point(at: time) else { return nil }
        return AircraftCard.Contact(
            date: date,
            address: track.address,
            name: track.name,
            registration: track.registration,
            distance: point.position.distance,
            altitude: point.altitude
        )
    }
}

extension SQLiteConnection {
    /// The widget extension or an earlier launch may have been faster, so what is already there remains.
    fileprivate func insert(_ addition: Addition) throws {
        let date = Value.real(addition.contact.date.timeIntervalSince1970)
        if let type = addition.type {
            try execute(
                "INSERT OR IGNORE INTO card VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                [.text(type.code.string), .integer(type.scarcity.rawValue)] + addition.contact.values
            )
        }
        if let airline = addition.airline {
            try execute("INSERT OR IGNORE INTO collected_airline VALUES (?, ?)", [.text(airline.string), date])
        }
        if let country = addition.country {
            try execute("INSERT OR IGNORE INTO collected_country VALUES (?, ?)", [.text(country.string), date])
        }
    }

    /// - Parameter type: `nil` if it is unknown.
    fileprivate func insertSighting(of type: ShortCode?, on day: LocalDay, _ contact: AircraftCard.Contact) throws {
        try execute(
            "INSERT INTO seen_aircraft VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            [.text(type?.string ?? ""), .integer(day.number)] + contact.values
        )
    }

    fileprivate func merge(_ copy: CollectionCopy, in timeZone: TimeZone) throws {
        let known = try collectionContents()
        // The database rounds the dates.
        func isNews(_ date: Date, comparedWith known: Date?) -> Bool { known.map { date < $0 - 1 } ?? true }
        for (type, contact) in copy.firstContacts
        where isNews(contact.date, comparedWith: known.cards[type]?.firstContact.date) {
            let scarcity = known.cards[type]?.scarcity ?? Atlas.bundled.aircraftType(type)?.scarcity ?? .common
            try execute(
                "INSERT OR REPLACE INTO card VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                [.text(type.string), .integer(scarcity.rawValue)] + contact.values
            )
        }
        for (table, dates, knownDates) in [
            ("collected_airline", copy.airlines, known.airlines),
            ("collected_country", copy.countries, known.countries),
        ] {
            for (code, date) in dates where isNews(date, comparedWith: knownDates[code]) {
                try execute(
                    "INSERT OR REPLACE INTO \(table) VALUES (?, ?)",
                    [.text(code.string), .real(date.timeIntervalSince1970)]
                )
            }
        }
        var days = known.sightingDays
        for (type, contact) in copy.firstSightings
        where isNews(contact.date, comparedWith: known.cards[type]?.firstSighting?.date) {
            // The user may have been in another time zone.
            let day = LocalDay(contact.date, in: timeZone)
            let localDay =
                [day, day.advanced(by: -1), day.advanced(by: 1)].first(where: copy.sightingDays.contains) ?? day
            try insertSighting(of: type, on: localDay, contact)
            days.insert(localDay)
        }
        // On the other days, the user has only seen types that they already knew.
        for day in copy.sightingDays.subtracting(days) {
            let contact = AircraftCard.Contact(
                date: day.noon(in: timeZone),
                address: AircraftAddress(rawValue: 0),
                name: "",
                registration: .empty,
                distance: 0,
                altitude: .unknown
            )
            try insertSighting(of: nil, on: day, contact)
        }
    }

    fileprivate func collectionContents() throws -> CollectionContents {
        var contents = CollectionContents()
        try forEachRow(
            of: "SELECT type, scarcity, date, address, name, registration, distance, altitude FROM card",
            []
        ) { row in
            let type = ShortCode(row.text(0))
            let stored = AircraftType.Scarcity(rawValue: row.integer(1)) ?? .common
            let scarcity = max(stored, Atlas.bundled.aircraftType(type)?.scarcity ?? .common)
            contents.cards[type] = AircraftCard(
                type: type,
                scarcity: scarcity,
                firstContact: AircraftCard.Contact(row, from: 2)
            )
        }
        // With `MIN`, SQLite takes the other columns from the same row.
        try forEachRow(
            of:
                "SELECT type, MIN(date), address, name, registration, distance, altitude FROM seen_aircraft GROUP BY type",
            []
        ) { contents.cards[ShortCode($0.text(0))]?.firstSighting = AircraftCard.Contact($0, from: 1) }
        func dates(_ table: String) throws -> [ShortCode: Date] {
            let rows = try query("SELECT code, date FROM \(table)") {
                (ShortCode($0.text(0)), Date(timeIntervalSince1970: $0.real(1)))
            }
            return Dictionary(rows) { first, _ in first }
        }
        contents.airlines = try dates("collected_airline")
        contents.countries = try dates("collected_country")
        let days = try query("SELECT DISTINCT day FROM seen_aircraft") { LocalDay(number: $0.integer(0)) }
        contents.sightingDays = Set(days)
        return contents
    }
}

extension AircraftCard.Contact {
    /// In the order of the columns.
    fileprivate var values: [SQLiteConnection.Value] {
        [
            .real(date.timeIntervalSince1970), .integer(Int(address.rawValue)), .text(name),
            .text(registration.string), .real(distance), altitude.feet.map { .real($0) } ?? .null,
        ]
    }

    /// - Parameter column: The first one that belongs to the contact.
    fileprivate init(_ row: SQLiteConnection.Row, from column: Int32) {
        self.init(
            date: Date(timeIntervalSince1970: row.real(column)),
            address: AircraftAddress(rawValue: UInt32(row.integer(column + 1))),
            name: row.text(column + 2),
            registration: ShortCode(row.text(column + 3)),
            distance: row.real(column + 4),
            altitude: row.isNull(column + 5) ? .unknown : .feet(row.real(column + 5))
        )
    }
}
