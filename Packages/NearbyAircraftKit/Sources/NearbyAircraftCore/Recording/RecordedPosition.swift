import Foundation

/// A position in the recording, with the name that the aircraft had at that moment.
struct RecordedPosition: Sendable {
    let date: Date
    /// The timestamp is the date, because the time of the engine has no meaning in a later launch.
    let report: PositionReport

    init(_ track: Track, date: Date) {
        self.date = date
        var report = PositionReport(
            address: track.address,
            position: track.position,
            timestamp: Timestamp(seconds: date.timeIntervalSince1970)
        )
        report.callsign = track.callsign
        report.registration = track.registration
        report.type = track.type
        report.category = track.category
        report.isMilitary = track.isMilitary
        report.altitude = track.altitude
        report.verticalRate = track.verticalRate
        report.groundSpeed = track.groundSpeed
        report.heading = track.heading
        report.squawk = track.squawk
        self.report = report
    }

    // MARK: Storage

    static let table = """
        CREATE TABLE recorded_position(
            date REAL,
            address INTEGER,
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            altitude REAL,
            is_on_ground INTEGER NOT NULL,
            ground_speed REAL NOT NULL,
            heading REAL,
            callsign TEXT NOT NULL,
            registration TEXT NOT NULL,
            type TEXT NOT NULL,
            category TEXT NOT NULL,
            is_military INTEGER NOT NULL,
            squawk INTEGER,
            PRIMARY KEY (date, address)
        ) WITHOUT ROWID
        """

    func insert(into connection: SQLiteConnection) throws {
        try connection.execute(
            "INSERT OR IGNORE INTO recorded_position VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            [
                .real(date.timeIntervalSince1970), .integer(Int(report.address.rawValue)),
                .real(report.position.latitude), .real(report.position.longitude),
                report.altitude.feet.map { .real($0) } ?? .null, .integer(report.altitude.isGround ? 1 : 0),
                .real(report.groundSpeed ?? 0), report.heading.map { .real($0) } ?? .null,
                .text(report.callsign.string),
                .text(report.registration.string), .text(report.type.string), .text(report.category.string),
                .integer(report.isMilitary ? 1 : 0), report.squawk.map { .integer(Int($0.rawValue)) } ?? .null,
            ]
        )
    }

    init(_ row: SQLiteConnection.Row) {
        let seconds = row.real(0)
        date = Date(timeIntervalSince1970: seconds)
        var report = PositionReport(
            address: AircraftAddress(rawValue: UInt32(clamping: row.integer(1))),
            position: Coordinate(clampingLatitude: row.real(2), longitude: row.real(3)),
            timestamp: Timestamp(seconds: seconds)
        )
        report.altitude = row.integer(5) != 0 ? .ground : row.isNull(4) ? .unknown : .feet(row.real(4))
        report.groundSpeed = row.real(6)
        report.heading = row.isNull(7) ? nil : row.real(7)
        report.callsign = ShortCode(row.text(8))
        report.registration = ShortCode(row.text(9))
        report.type = ShortCode(row.text(10))
        report.category = ShortCode(row.text(11))
        report.isMilitary = row.integer(12) != 0
        report.squawk = row.isNull(13) ? nil : Squawk(rawValue: UInt16(clamping: row.integer(13)))
        self.report = report
    }
}

/// Selects the positions of an aircraft that are worth recording.
///
/// While an aircraft flies straight ahead, its position follows from an earlier one. Only a fraction of the positions has to be
/// recorded, and the playback looks the same.
struct PositionSelection: Sendable {
    /// The last selected position.
    private var selected: RecordedPosition
    /// The latest position, if it was not selected.
    private var skipped: RecordedPosition?

    /// An aircraft that flies straight ahead is recorded at least this often.
    private static let maximumInterval: Seconds = 90
    private static let positionTolerance: NauticalMiles = 0.05
    private static let altitudeTolerance: Feet = 100
    private static let headingTolerance: Degrees = 4

    init(_ position: RecordedPosition) { selected = position }

    var latestDate: Date { (skipped ?? selected).date }

    /// Returns the positions to record because of a new one.
    mutating func add(_ position: RecordedPosition) -> [RecordedPosition] {
        guard position.date > latestDate else { return [] }
        if isPredicted(position) {
            skipped = position
            return []
        }
        // The last position on the predicted path marks where the aircraft started to turn. Without it, the playback would
        // show a wide curve instead.
        let isMarkedStart = position.date.timeIntervalSince(selected.date) < Self.maximumInterval
        defer { (selected, skipped) = (position, nil) }
        return (isMarkedStart ? skipped.map { [$0] } ?? [] : []) + [position]
    }

    /// Returns the latest position if it was not selected. Without it, the aircraft would seem to disappear too early.
    mutating func finish() -> RecordedPosition? {
        guard let skipped else { return nil }
        (selected, self.skipped) = (skipped, nil)
        return skipped
    }

    /// Whether the aircraft is where it would be if it had flown straight ahead since the last selected position.
    private func isPredicted(_ position: RecordedPosition) -> Bool {
        let elapsed = position.date.timeIntervalSince(selected.date)
        let (old, new) = (selected.report, position.report)
        guard elapsed < Self.maximumInterval, old.altitude.isGround == new.altitude.isGround else { return false }
        guard let oldHeading = old.heading, let newHeading = new.heading,
            abs(signedDegrees(newHeading - oldHeading)) < Self.headingTolerance
        else { return old.position == new.position && old.altitude == new.altitude }
        let distance = (old.groundSpeed ?? 0) * elapsed / 3600
        let point = LocalProjection(center: old.position).point(of: new.position)
        let deviation = hypot(
            point.x - sin(oldHeading * radiansPerDegree) * distance,
            point.y - cos(oldHeading * radiansPerDegree) * distance
        )
        guard deviation < Self.positionTolerance else { return false }
        guard let oldAltitude = old.altitude.feet, let newAltitude = new.altitude.feet else {
            return old.altitude == new.altitude
        }
        return abs(oldAltitude + old.verticalRate * elapsed / 60 - newAltitude) < Self.altitudeTolerance
    }
}
