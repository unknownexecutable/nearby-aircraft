import Foundation

/// Remembers the aircraft that the user and their friends have handed to each other.
package actor HandoffLog {
    package struct Contents: Sendable, Codable, Equatable {
        /// What the user has handed off, until the recipient has seen it.
        package fileprivate(set) var sent: [Handoff] = []
        /// What the user has taken over, and when.
        package fileprivate(set) var taken: [Handoff.ID: Date] = [:]
        /// How many handoffs of the user were successful on each day.
        fileprivate(set) var completedCounts: [LocalDay: Int] = [:]

        /// Both users get points for a handoff, so that it is worth looking up.
        package var points: [LocalDay: Int] { completedCounts.mapValues { Handoff.points * $0 } }
    }

    package nonisolated let contents = AsyncCurrentValue(Contents())
    private let database: Database
    private let environment: CoreEnvironment
    private var isLoaded = false

    private static let storageKey = "handoffs"
    /// Until then, the other user should have opened the app once.
    private static let maximumAge: Seconds = 2 * 86_400

    init(database: Database, environment: CoreEnvironment) {
        self.database = database
        self.environment = environment
    }

    package func load() async {
        do {
            try await loadIfNeeded()
        } catch {
            environment.logError("The handoffs cannot be loaded: \(error)")
        }
    }

    private func loadIfNeeded() async throws {
        guard !isLoaded else { return }
        let stored = try await database.read { try $0.value(Contents.self, for: Self.storageKey) }
        // Another call may have been faster.
        guard !isLoaded else { return }
        isLoaded = true
        if let stored { contents.sendIfChanged(stored) }
    }

    /// If the log cannot be stored, it still contains the handoff until the app is terminated. By then, the friend has usually got it.
    ///
    /// - Throws: If the log cannot be loaded.
    package func add(_ handoff: Handoff) async throws {
        try await loadIfNeeded()
        do {
            try await change { $0.sent.append(handoff) }
        } catch {
            environment.logError("A handoff cannot be stored: \(error)")
        }
    }

    /// Remembers that the user has seen an aircraft that a friend has handed off.
    package func take(_ id: Handoff.ID) async throws {
        let (date, today) = (environment.clock.date, today)
        try await change { contents in
            guard contents.taken.updateValue(date, forKey: id) == nil else { return }
            contents.completedCounts[today, default: 0] += 1
        }
    }

    /// Remembers that friends have seen what the user has handed off.
    package func complete(_ ids: Set<Handoff.ID>) async throws {
        let today = today
        try await change { contents in
            let count = contents.sent.count
            contents.sent.removeAll { ids.contains($0.id) }
            if contents.sent.count < count {
                contents.completedCounts[today, default: 0] += count - contents.sent.count
            }
        }
    }

    func storedCounts() async throws -> [LocalDay: Int] {
        try await loadIfNeeded()
        return contents.value.completedCounts
    }

    /// Takes over the numbers from another device of the user where they are larger.
    func merge(_ counts: [LocalDay: Int]) async throws {
        try await change { $0.completedCounts.merge(counts, uniquingKeysWith: max) }
    }

    private var today: LocalDay { LocalDay(environment.clock.date, in: environment.timeZone) }

    private func change(_ body: (inout Contents) -> Void) async throws {
        try await loadIfNeeded()
        let old = contents.value
        var new = old
        body(&new)
        let oldestDate = environment.clock.date - Self.maximumAge
        new.sent.removeAll { $0.viewDate < oldestDate }
        new.taken = new.taken.filter { $0.value >= oldestDate }
        guard new != old else { return }
        contents.send(new)
        try await database.write { [new] in try $0.setValue(new, for: Self.storageKey) }
    }
}
