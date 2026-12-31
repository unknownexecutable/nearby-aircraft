import Foundation

/// A period that was recorded without interruption.
public struct RecordedPeriod: Sendable, Hashable, Identifiable {
    public let start: Date
    public let end: Date

    public var id: Date { start }
    public var duration: Seconds { end.timeIntervalSince(start) }
}

/// Records the traffic and returns it for a playback.
///
/// The recording never leaves the device. It reveals which places the user has looked at, so it is deleted after some time,
/// and the user can delete it or turn it off.
public actor TrafficRecorder {
    private let database: Database
    private let tracks: TrackStore
    private let environment: CoreEnvironment
    /// In bytes.
    private let maximumSize: Int
    /// How long the user wants to keep the traffic. 0 turns the recording off.
    private let recordedHours: @Sendable () -> Int

    private var selections: [AircraftAddress: PositionSelection] = [:]
    /// Selected positions that have not been written yet.
    private var unwritten: [RecordedPosition] = []
    private var lastRevision = 0
    private var lastWrite = Timestamp.distantPast
    /// Whether the recording was erased after the user has turned it off.
    private var isErased = false
    private var eraseCount = 0

    /// The number of positions that a ``TrafficRecording`` can contain. It has to fit into the memory of the device.
    package static let maximumPositionCount = 400_000

    static let schema =
        RecordedPosition.table + "; CREATE TABLE recorded_period(start_date REAL PRIMARY KEY, end_date REAL NOT NULL)"
    private static let writeInterval: Seconds = 30
    /// A recording continues after an interruption of up to this time.
    private static let maximumGap: Seconds = 150

    /// - Parameter maximumSize: The default is enough for a day of traffic around a large city, or for a few hours of a whole
    ///   country.
    init(
        database: Database,
        tracks: TrackStore,
        environment: CoreEnvironment,
        maximumSize: Int = 60_000_000,
        recordedHours: @escaping @Sendable () -> Int
    ) {
        self.database = database
        self.tracks = tracks
        self.environment = environment
        self.maximumSize = maximumSize
        self.recordedHours = recordedHours
    }

    // MARK: Recording

    /// Records until the task is cancelled.
    func run() async {
        lastRevision = tracks.snapshot.revision
        lastWrite = environment.clock.now
        for await snapshot in tracks.snapshots.values {
            guard recordedHours() > 0 else {
                if !isErased { await eraseUnwantedRecording() }
                continue
            }
            isErased = false
            select(from: snapshot)
            if environment.clock.now - lastWrite >= Self.writeInterval { await write() }
        }
        selectLatestPositions()
        await write()
        selections = [:]
    }

    private func select(from snapshot: TrackSnapshot) {
        let clock = environment.clock
        for track in snapshot.tracks.values where track.revision > lastRevision {
            let position = RecordedPosition(track, date: clock.date(of: track.timestamp))
            if selections[track.address] == nil {
                selections[track.address] = PositionSelection(position)
                unwritten.append(position)
            } else {
                unwritten += selections[track.address]?.add(position) ?? []
            }
        }
        lastRevision = snapshot.revision
        for address in selections.keys where snapshot[address] == nil {
            if let last = selections[address]?.finish() { unwritten.append(last) }
            selections[address] = nil
        }
    }

    private func selectLatestPositions() {
        for address in selections.keys {
            if let last = selections[address]?.finish() { unwritten.append(last) }
        }
    }

    private func write() async {
        lastWrite = environment.clock.now
        let (positions, eraseCount) = (unwritten, eraseCount)
        unwritten = []
        guard let start = positions.map(\.date).min(), let end = positions.map(\.date).max() else { return }
        let oldestDate = environment.clock.date - Double(recordedHours()) * 3600
        do {
            try await database.write { [maximumSize] connection in
                for position in positions { try position.insert(into: connection) }
                try connection.addRecordedPeriod(from: start, to: end, maximumGap: Self.maximumGap)
                try connection.deleteRecording(before: oldestDate)
                if try connection.usedSize > maximumSize { try connection.deleteFirstQuarterOfRecording() }
            }
        } catch {
            environment.logError("The recording cannot be written: \(error)")
            // The database can be unavailable for a long time, for example because the disk is full. What the user has erased
            // in the meantime must not come back.
            if positions.count < 50_000, eraseCount == self.eraseCount { unwritten = positions + unwritten }
        }
    }

    /// Deletes everything that has been recorded.
    func erase() async throws {
        eraseCount += 1
        selections = [:]
        unwritten = []
        lastRevision = tracks.snapshot.revision
        try await database.write { try $0.deleteRecording(before: .distantFuture) }
        // Returns the space to the device. This is not possible in a transaction.
        try await database.read { try $0.execute("VACUUM") }
    }

    private func eraseUnwantedRecording() async {
        do {
            try await erase()
            isErased = true
        } catch {
            environment.logError("The recording cannot be erased: \(error)")
        }
    }

    // MARK: Reading

    /// The oldest one is first.
    public func periods() async throws -> [RecordedPeriod] {
        try await database.read { try $0.recordedPeriods() }
    }

    /// Returns the traffic of a period on a map.
    ///
    /// - Parameter maximumCount: If there are more positions than this, the recording ends early.
    package func recording(
        of period: ClosedRange<Date>,
        on viewport: MapViewport,
        maximumCount: Int = maximumPositionCount
    ) async throws -> TrafficRecording {
        await writeLatestPositions()
        let bounds = viewport.boundingBox(expandedBy: 0.25)
        // Includes the last position before an aircraft has entered the map or the period, and the first one after it has
        // left.
        let area = bounds.expanded(by: 60)
        let dates = period.lowerBound - Self.maximumGap...period.upperBound + Self.maximumGap
        return try await database.read { connection in
            var builder = TrafficRecording.Builder(bounds: bounds, projection: viewport.projection)
            try connection.forEachPosition(in: dates, area, maximumCount: maximumCount) { builder.add($0) }
            var end = period.upperBound
            if builder.count == maximumCount { end = builder.lastDate.clamped(to: period) }
            return builder.recording(of: period.lowerBound...end)
        }
    }

    /// Returns the paths of all aircraft around a place.
    package func paths(in period: ClosedRange<Date>, around area: CoverageArea) async throws -> [RecordedPath] {
        await writeLatestPositions()
        // A path does not end exactly at the edge.
        let bounds = BoundingBox(around: area.center, radius: area.radius + 15)
        return try await database.read { connection in
            var builder = RecordedPath.Builder(center: area.center)
            try connection.forEachPosition(in: period, bounds, maximumCount: Self.maximumPositionCount) {
                builder.add($0)
            }
            return builder.paths()
        }
    }

    /// The user may want to see the last minute as well.
    private func writeLatestPositions() async {
        selectLatestPositions()
        await write()
    }
}

extension SQLiteConnection {
    /// The oldest position is first.
    fileprivate func forEachPosition(
        in period: ClosedRange<Date>,
        _ area: BoundingBox,
        maximumCount: Int,
        _ body: (RecordedPosition) -> Void
    ) throws {
        try forEachRow(
            of: """
                SELECT * FROM recorded_position WHERE date BETWEEN ? AND ? AND \(BoundingBox.containsLocation)
                ORDER BY date LIMIT \(maximumCount)
                """,
            [period.lowerBound, period.upperBound].map { .real($0.timeIntervalSince1970) } + area.parameters
        ) { body(RecordedPosition($0)) }
    }

    fileprivate func recordedPeriods() throws -> [RecordedPeriod] {
        try query("SELECT start_date, end_date FROM recorded_period ORDER BY start_date") { row in
            RecordedPeriod(
                start: Date(timeIntervalSince1970: row.real(0)),
                end: Date(timeIntervalSince1970: row.real(1))
            )
        }
    }

    /// Adds a period and joins it with those that are close to it.
    ///
    /// The new period is not always the latest one, because the user can set the clock back.
    fileprivate func addRecordedPeriod(from start: Date, to end: Date, maximumGap: Seconds) throws {
        let neighbors = try recordedPeriods().filter { $0.start <= end + maximumGap && $0.end >= start - maximumGap }
        for period in neighbors {
            try execute(
                "DELETE FROM recorded_period WHERE start_date = ?",
                [.real(period.start.timeIntervalSince1970)]
            )
        }
        let (starts, ends) = (neighbors.map(\.start) + [start], neighbors.map(\.end) + [end])
        try execute(
            "INSERT INTO recorded_period VALUES (?, ?)",
            [starts.min(), ends.max()].compactMap(\.self).map { .real($0.timeIntervalSince1970) }
        )
    }

    fileprivate func deleteRecording(before date: Date) throws {
        let parameter = [Value.real(date.timeIntervalSince1970)]
        try execute("DELETE FROM recorded_position WHERE date < ?", parameter)
        try execute("DELETE FROM recorded_period WHERE end_date < ?", parameter)
        try execute("UPDATE recorded_period SET start_date = ?1 WHERE start_date < ?1", parameter)
    }

    fileprivate func deleteFirstQuarterOfRecording() throws {
        let periods = try recordedPeriods()
        guard let start = periods.first?.start, let end = periods.last?.end else { return }
        try deleteRecording(before: start + end.timeIntervalSince(start) / 4)
    }
}
