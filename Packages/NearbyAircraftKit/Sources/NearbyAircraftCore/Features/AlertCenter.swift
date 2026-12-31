import Foundation

/// Describes which aircraft the user wants to be notified about.
public struct AlertRule: Sendable, Hashable, Codable, Identifiable {
    public let id: UUID
    public var name: String
    public var filter: TrackFilter
    /// From where the engine observes the sky, or `nil` for any distance.
    public var maximumDistance: NauticalMiles?

    public init(id: UUID = UUID(), name: String, filter: TrackFilter, maximumDistance: NauticalMiles? = nil) {
        self.id = id
        self.name = name
        self.filter = filter
        self.maximumDistance = maximumDistance
    }

    /// Whether the rule has a name and at least one condition. Without one, it would report every aircraft.
    public var isComplete: Bool { !name.isEmpty && (maximumDistance != nil || !filter.isEmpty) }
}

/// An aircraft that has started to match a rule.
public struct AircraftAlert: Sendable, Hashable, Codable, Identifiable {
    public let id: UUID
    public let ruleID: AlertRule.ID
    /// The name of the rule at that moment.
    public let ruleName: String
    public let address: AircraftAddress
    public let aircraftName: String
    public let type: ShortCode
    public let altitude: Altitude
    /// `nil` if it was not known where the user was.
    public let distance: NauticalMiles?
    public let date: Date
}

/// Reports aircraft in the air that start to match a rule of the user.
public actor AlertCenter {
    private struct State: Codable, Equatable {
        var rules: [AlertRule] = []
        var alerts: [AircraftAlert] = []
        /// When each aircraft last matched. A new rule has no entry until the first check.
        var lastMatches: [AlertRule.ID: [AircraftAddress: Date]] = [:]
    }

    package nonisolated let rules = AsyncCurrentValue<[AlertRule]>([])
    /// The latest ones are first.
    package nonisolated let alerts = AsyncCurrentValue<[AircraftAlert]>([])

    private let database: Database
    private let environment: CoreEnvironment
    /// `nil` until it has been loaded.
    private var state: State?
    private var lastRevision = 0

    /// An aircraft is reported again only after it has not matched for this time.
    private static let pause: Seconds = 3600
    /// A rule that matches too many aircraft must not flood the user.
    private static let maximumCountPerHour = 12
    private static let maximumAlertCount = 100
    private static let storageKey = "alerts"

    init(database: Database, environment: CoreEnvironment) {
        self.database = database
        self.environment = environment
    }

    // MARK: Rules

    /// Adds a rule or replaces the one with the same identifier.
    package func setRule(_ rule: AlertRule) async throws {
        try await change { state in
            if let index = state.rules.firstIndex(where: { $0.id == rule.id }) {
                state.rules[index] = rule
            } else {
                state.rules.append(rule)
            }
            state.lastMatches[rule.id] = nil
        }
    }

    /// Removes a rule and its alerts.
    public func removeRule(_ id: AlertRule.ID) async throws {
        try await change { state in
            state.rules.removeAll { $0.id == id }
            state.alerts.removeAll { $0.ruleID == id }
            state.lastMatches[id] = nil
        }
    }

    public func removeAlerts() async throws { try await change { $0.alerts = [] } }

    /// Makes a change of the user, but only if it can be stored.
    private func change(_ body: (inout State) -> Void) async throws {
        var changed = try await loadedState()
        body(&changed)
        try await write(changed)
        // During the write, a check can have added an alert.
        var current = state ?? changed
        body(&current)
        publish(current)
        if current != changed { try await save() }
    }

    // MARK: Matching

    /// Compares the aircraft that have changed since the last call with all rules.
    ///
    /// - Parameter isUserWatching: Whether the user sees the traffic. Aircraft that already match a new rule are then no news.
    func check(_ snapshot: TrackSnapshot, near location: Coordinate?, isUserWatching: Bool = true) async {
        do {
            let old = try await loadedState()
            guard !old.rules.isEmpty else { return }
            var state = old
            let tracks = snapshot.tracks.values.filter { $0.revision > lastRevision }
            lastRevision = snapshot.revision
            for rule in state.rules {
                let isNews = !isUserWatching || state.lastMatches[rule.id] != nil
                let matches = updateMatches(of: rule, with: tracks, near: location, in: &state)
                if isNews { report(matches, of: rule, in: &state) }
            }
            // The times alone are not worth a write every few seconds.
            publish(state)
            if state.alerts != old.alerts || state.lastMatches.count != old.lastMatches.count { try await save() }
        } catch {
            environment.logError("The alerts cannot be stored: \(error)")
        }
    }

    private typealias Match = (track: Track, distance: NauticalMiles?)

    /// Remembers which aircraft match a rule, and returns those that have not matched it within the last hour.
    private func updateMatches(
        of rule: AlertRule,
        with tracks: [Track],
        near location: Coordinate?,
        in state: inout State
    ) -> [Match] {
        let (now, date) = (environment.clock.now, environment.clock.date)
        let matches = tracks.compactMap { track -> Match? in
            // After a pause of the app, the last list is minutes old, and nobody knows where the aircraft are.
            guard rule.filter.matches(track), track.isCurrent(at: now),
                // At an airport, everything that taxis by would match. The addresses that a ground station makes up change
                // during a flight, so the same aircraft would be reported again and again.
                !track.altitude.isGround, !track.address.isSynthetic
            else { return nil }
            let distance = location?.distance(to: track.position(at: now))
            if let maximumDistance = rule.maximumDistance, distance ?? .infinity > maximumDistance { return nil }
            return (track, distance)
        }
        // A clock that was set back must not silence the rule.
        let lastMatches = (state.lastMatches[rule.id] ?? [:]).filter {
            abs(date.timeIntervalSince($0.value)) < Self.pause
        }
        state.lastMatches[rule.id] = lastMatches.merging(matches.map { ($0.track.address, date) }) { $1 }
        return matches.filter { lastMatches[$0.track.address] == nil }
    }

    private func report(_ matches: [Match], of rule: AlertRule, in state: inout State) {
        let date = environment.clock.date
        let recentCount = state.alerts.count { $0.ruleID == rule.id && abs(date.timeIntervalSince($0.date)) < 3600 }
        // If there are too many, the closest ones are reported.
        let new = matches.sorted { ($0.distance ?? 0, $0.track.address) < ($1.distance ?? 0, $1.track.address) }
            .prefix(max(0, Self.maximumCountPerHour - recentCount))
            .map { track, distance in
                AircraftAlert(
                    id: UUID(),
                    ruleID: rule.id,
                    ruleName: rule.name,
                    address: track.address,
                    aircraftName: track.name,
                    type: track.type,
                    altitude: track.altitude,
                    distance: distance,
                    date: date
                )
            }
        state.alerts = Array((new + state.alerts).prefix(Self.maximumAlertCount))
    }

    // MARK: Storage

    /// Publishes what has been stored, before the first check.
    ///
    /// - Returns: `false` if the database is not available.
    @discardableResult
    package func load() async -> Bool {
        do {
            _ = try await loadedState()
            return true
        } catch {
            environment.logError("The alerts cannot be loaded: \(error)")
            return false
        }
    }

    private func loadedState() async throws -> State {
        if let state { return state }
        let stored = try await database.read { try $0.value(State.self, for: Self.storageKey) } ?? State()
        // Another call may have been faster.
        if let state { return state }
        publish(stored)
        return stored
    }

    private func write(_ state: State) async throws {
        try await database.write { try $0.setValue(state, for: Self.storageKey) }
    }

    /// Stores the current state, and again if it has changed in the meantime. Whatever the order of the writes, the last one
    /// contains everything.
    private func save() async throws {
        var stored: State?
        while let state, state != stored {
            try await write(state)
            stored = state
        }
    }

    private func publish(_ state: State) {
        // The first check with a new rule has to see all aircraft, not only those that have changed.
        if state.rules != self.state?.rules { lastRevision = 0 }
        self.state = state
        rules.sendIfChanged(state.rules)
        alerts.sendIfChanged(state.alerts)
    }

    /// Stores the times of the last matches, before the app is suspended.
    func finish() async {
        guard state?.rules.isEmpty == false else { return }
        do {
            try await save()
        } catch {
            environment.logError("The alerts cannot be stored: \(error)")
        }
    }
}
