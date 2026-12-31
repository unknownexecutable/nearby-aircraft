import Foundation

/// Finds out what flies where the user is, and chooses three targets from that every day.
public actor DailyTargets {
    private struct State: Codable, Equatable {
        var day: LocalDay
        var targets: [DailyTarget]
        /// The difficulties of the targets that were reached on each day. Every day has one target of each.
        var reached: [LocalDay: Set<DailyTarget.Difficulty>]
    }

    /// Empty until they have been chosen.
    package nonisolated let targets = AsyncCurrentValue<[DailyTarget]>([])
    /// The points for the targets that were reached on each day.
    package nonisolated let points = AsyncCurrentValue<[LocalDay: Int]>([:])

    private let database: Database
    private let environment: CoreEnvironment
    private var state: State?
    /// What has been counted today, at ``place``.
    private var countedGoals: Set<DailyTarget.Goal> = []
    private var place: Int?

    private static let storageKey = "dailyTargets"
    /// With fewer days, the current traffic says more than the past.
    private static let minimumDayCount = 3

    /// On how many days an aircraft with each goal has been in view at a place, and the days on which there was any.
    static let schema = """
        CREATE TABLE view_count(
            place INTEGER,
            goal TEXT,
            day_count INTEGER NOT NULL,
            last_day INTEGER NOT NULL,
            PRIMARY KEY (place, goal)
        ) WITHOUT ROWID;
        CREATE TABLE view_day(place INTEGER, day INTEGER, PRIMARY KEY (place, day)) WITHOUT ROWID;
        """

    init(database: Database, environment: CoreEnvironment) {
        self.database = database
        self.environment = environment
    }

    private var today: LocalDay { LocalDay(environment.clock.date, in: environment.timeZone) }

    /// Publishes the targets that were chosen earlier today.
    package func load() async {
        guard state == nil else { return }
        do {
            let stored = try await storedState()
            if state == nil, let stored { publish(stored) }
        } catch {
            environment.logError("The targets of the day cannot be loaded: \(error)")
        }
    }

    // MARK: Statistics

    /// Counts what is in view, and chooses new targets if a day has begun.
    func record(_ scene: SkyScene, seenTypes: Set<ShortCode>) async {
        await load()
        let (day, place) = (today, Self.place(of: scene.area.center))
        if state?.day != day || self.place != place { (self.place, countedGoals) = (place, []) }
        let inView = scene.flights.filter { flight in
            flight.track.countsAsSighting(at: scene.timestamp) && scene.isInView(flight, at: scene.timestamp)
        }
        let goals = inView.reduce(into: Set<DailyTarget.Goal>()) {
            $0.formUnion(DailyTarget.Goal.goals(for: $1.track, at: $1.track.altitude))
        }
        let newGoals = goals.subtracting(countedGoals)
        guard !newGoals.isEmpty || state?.day != day, !scene.flights.isEmpty else { return }
        do {
            if state?.day != day { try await chooseTargets(for: day, at: place, in: scene, seenTypes: seenTypes) }
            try await database.write { try $0.count(newGoals, on: day, at: place) }
            if self.place == place { countedGoals.formUnion(newGoals) }
        } catch {
            environment.logError("The targets of the day cannot be stored: \(error)")
        }
    }

    /// Forgets what has been in view where. The targets and the points remain.
    func deleteStatistics() async throws {
        countedGoals = []
        try await database.write { connection in
            try connection.execute("DELETE FROM view_count")
            try connection.execute("DELETE FROM view_day")
        }
    }

    /// Squares of one degree, in which about the same aircraft are in view.
    private static func place(of location: Coordinate) -> Int {
        Int(location.latitude.rounded(.down)) * 1000 + Int(location.longitude.rounded(.down))
    }

    private func chooseTargets(
        for day: LocalDay,
        at place: Int,
        in scene: SkyScene,
        seenTypes: Set<ShortCode>
    ) async throws {
        let statistics = try await database.read { try $0.goalStatistics(before: day, at: place) }
        let probabilities =
            statistics.dayCount >= Self.minimumDayCount
            ? statistics.counts.mapValues { min(1, Double($0) / Double(statistics.dayCount)) }
            : Self.probabilities(from: scene)
        let selection = TargetSelection(probabilities: probabilities, seenTypes: seenTypes, day: day)
        let stored = try await storedState()
        // Another call may have been faster.
        guard state?.day != day else { return }
        // What another device has reached can have arrived in the meantime.
        let reached = (state ?? stored)?.reached ?? [:]
        try await store(State(day: day, targets: selection.targets, reached: reached))
    }

    /// Guesses what will come today from what is in the area now.
    ///
    /// About every third aircraft in the area will come into view. If it has a common type, others will follow. In the recorded
    /// traffic, one of the same type came into view within two hours in 66 percent of the cases, but in 26 percent if the type is
    /// rare.
    private static func probabilities(from scene: SkyScene) -> [DailyTarget.Goal: Double] {
        var counts: [DailyTarget.Goal: Int] = [:]
        for flight in scene.flights {
            for goal in DailyTarget.Goal.goals(for: flight.track, at: flight.track.altitude) {
                counts[goal, default: 0] += 1
            }
        }
        let shares = counts.map { goal, count in
            (goal, 1 - exp(-Double(count) * (goal.isRareType ? 1.0 / 6 : 1.0 / 3)))
        }
        return Dictionary(uniqueKeysWithValues: shares)
    }

    // MARK: Solutions

    /// Returns the targets for which the user gets points because they have seen an aircraft.
    func addSighting(
        of track: Track,
        at altitude: Altitude,
        seenTypes: Set<ShortCode>
    ) async throws -> [DailyTarget] {
        guard var state, state.day == today else { return [] }
        var reached: [DailyTarget] = []
        for index in state.targets.indices {
            let target = state.targets[index]
            guard !target.solutions.contains(track.name),
                target.goal.isReached(by: track, at: altitude, seenTypes: seenTypes)
            else { continue }
            state.targets[index].solutions.append(track.name)
            // They can already have reached one of the same difficulty today, with another device or before they have installed the
            // app again.
            if target.solutions.isEmpty, state.reached[state.day, default: []].insert(target.difficulty).inserted {
                state.targets[index].hasBroughtPoints = true
                reached.append(state.targets[index])
            }
        }
        if state != self.state { try await store(state) }
        return reached
    }

    /// Opens the targets again that the user has only reached with aircraft that they have not seen after all.
    ///
    /// - Parameter names: The aircraft that they have seen today.
    func removeSolutions(except names: Set<String>) async throws {
        guard var state, state.day == today else { return }
        for index in state.targets.indices where !state.targets[index].solutions.isEmpty {
            state.targets[index].solutions.removeAll { !names.contains($0) }
            guard state.targets[index].solutions.isEmpty, state.targets[index].hasBroughtPoints else { continue }
            state.targets[index].hasBroughtPoints = false
            state.reached[state.day]?.remove(state.targets[index].difficulty)
        }
        if state != self.state { try await store(state) }
    }

    // MARK: Storage

    func storedDifficulties() async throws -> [LocalDay: Set<DailyTarget.Difficulty>] {
        try await storedState()?.reached ?? [:]
    }

    /// Adds the targets that the user has reached with another device.
    func merge(_ reached: [LocalDay: Set<DailyTarget.Difficulty>]) async throws {
        let stored = try await storedState()
        let old = state ?? stored ?? State(day: LocalDay(number: 0), targets: [], reached: [:])
        var new = old
        new.reached.merge(reached) { $0.union($1) }
        if new != old { try await store(new) }
    }

    private func storedState() async throws -> State? {
        try await database.read { try $0.value(State.self, for: Self.storageKey) }
    }

    private func store(_ state: State) async throws {
        // Before the database is ready, because the next change can already come and has to begin with this one.
        publish(state)
        try await database.write { try $0.setValue(state, for: Self.storageKey) }
    }

    private func publish(_ state: State) {
        self.state = state
        targets.sendIfChanged(state.day == today ? state.targets : [])
        points.sendIfChanged(state.reached.mapValues { $0.reduce(0) { $0 + $1.points } })
    }
}

extension DailyTarget.Goal {
    fileprivate var isRareType: Bool {
        guard case .type(let code) = self, let type = Atlas.bundled.aircraftType(code) else { return false }
        return type.scarcity >= .rare
    }
}

extension SQLiteConnection {
    fileprivate func count(_ goals: Set<DailyTarget.Goal>, on day: LocalDay, at place: Int) throws {
        let parameters = [Value.integer(place), .integer(day.number)]
        try execute("INSERT OR IGNORE INTO view_day VALUES (?, ?)", parameters)
        for goal in goals {
            try execute(
                """
                INSERT INTO view_count VALUES (?1, ?3, 1, ?2)
                ON CONFLICT DO UPDATE SET day_count = day_count + 1, last_day = ?2 WHERE last_day <> ?2
                """,
                parameters + [.text(goal.key)]
            )
        }
    }

    fileprivate func goalStatistics(
        before day: LocalDay,
        at place: Int
    ) throws -> (dayCount: Int, counts: [DailyTarget.Goal: Int]) {
        let parameters = [Value.integer(place), .integer(day.number)]
        let dayCount = try query("SELECT count(*) FROM view_day WHERE place = ? AND day < ?", parameters) {
            $0.integer(0)
        }
        let counts = try query(
            "SELECT goal, day_count - (last_day >= ?2) FROM view_count WHERE place = ?1",
            parameters
        ) { (DailyTarget.Goal(key: $0.text(0)), $0.integer(1)) }
        let pairs = counts.compactMap { goal, count in goal.map { ($0, count) } }
        return (dayCount.first ?? 0, Dictionary(pairs) { first, _ in first })
    }
}
