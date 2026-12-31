import Foundation

/// Notices what is going on in the sky, and remembers it as long as the recorded traffic.
///
/// The events reveal where the user is, so they are treated like the recording.
public actor EventWatcher {
    /// Those that are still going on are first, and then the latest ones.
    package nonisolated let events = AsyncCurrentValue<[SkyEvent]>([])

    private let database: Database
    private let tracks: TrackStore
    private let environment: CoreEnvironment
    private let recordedHours: @Sendable () -> Int
    /// What has been noticed for the first time a moment ago. Some of it is gone in the next scan.
    private var unconfirmed: [(observation: EventObservation, date: Date)] = []
    /// What the database contains. `nil` if it could not be read yet.
    private var stored: [SkyEvent]?

    private static let interval: Seconds = 10
    /// How long something has to be noticed before it is believed.
    private static let confirmationTime: Seconds = 10
    private static let writeInterval: Seconds = 60
    private static let maximumCount = 300
    private static let storageKey = "events"

    init(
        database: Database,
        tracks: TrackStore,
        environment: CoreEnvironment,
        recordedHours: @escaping @Sendable () -> Int
    ) {
        self.database = database
        self.tracks = tracks
        self.environment = environment
        self.recordedHours = recordedHours
    }

    /// Watches the sky until the task is cancelled.
    func run() async {
        await load()
        // Some of it can have ended during a pause of the app.
        publish(events.value, on: environment.clock.date)
        var lastWrite = environment.clock.now
        // The only possible error is the cancellation.
        while (try? await environment.clock.sleep(for: Self.interval)) != nil {
            await update()
            guard environment.clock.now - lastWrite >= Self.writeInterval else { continue }
            await store()
            lastWrite = environment.clock.now
        }
        await store()
    }

    /// Forgets everything that has happened.
    func erase() async throws {
        unconfirmed = []
        events.send([])
        try await database.write { try $0.setValue(nil as [SkyEvent]?, for: Self.storageKey) }
        stored = []
    }

    // MARK: Watching

    private func update() async {
        let aircraft = await tracks.airborneAircraft(at: environment.clock.now)
        let date = environment.clock.date
        var events = events.value
        var unconfirmed: [(observation: EventObservation, date: Date)] = []
        for observation in EventDetector(aircraft).observations {
            if let index = events.firstIndex(where: { $0.goesOn(in: observation, on: date) }) {
                events[index].update(with: observation, on: date)
                continue
            }
            let first = self.unconfirmed.first { earlier in
                earlier.observation.kind == observation.kind
                    && earlier.observation.aircraft.contains { observation.includes($0.address) }
            }
            let firstDate = first?.date ?? date
            if date.timeIntervalSince(firstDate) >= Self.confirmationTime {
                let start = environment.clock.date(of: observation.start)
                events.append(SkyEvent(observation, start: start, end: date))
            } else {
                unconfirmed.append((observation, firstDate))
            }
        }
        self.unconfirmed = unconfirmed
        publish(events, on: date)
    }

    private func publish(_ events: [SkyEvent], on date: Date) {
        let events = events.map { event in
            var event = event
            event.isOver = event.isOver(on: date)
            return event
        }
        let recent = events.filter {
            !$0.isOver || date.timeIntervalSince($0.end) < Double(max(1, recordedHours())) * 3600
        }
        .sorted { $0.isOver == $1.isOver ? $0.start > $1.start : $1.isOver }
        self.events.sendIfChanged(Array(recent.prefix(Self.maximumCount)))
    }

    // MARK: Storage

    private func load() async {
        guard stored == nil else { return }
        do {
            let events = try await database.read { try $0.value([SkyEvent].self, for: Self.storageKey) } ?? []
            stored = events
            publish(events + self.events.value, on: environment.clock.date)
        } catch {
            environment.logError("The events cannot be loaded: \(error)")
        }
    }

    private func store() async {
        await load()
        let events = recordedHours() > 0 ? events.value : []
        guard let stored, events != stored else { return }
        do {
            try await database.write { try $0.setValue(events, for: Self.storageKey) }
            self.stored = events
        } catch {
            environment.logError("The events cannot be stored: \(error)")
        }
    }
}

extension SkyEvent {
    fileprivate init(_ observation: EventObservation, start: Date, end: Date) {
        id = UUID()
        kind = observation.kind
        aircraft = observation.aircraft.map(Aircraft.init)
        place = observation.place
        self.start = start
        self.end = end
        runway = observation.runway
        squawk = kind == .distress ? observation.aircraft.first?.squawk : nil
    }

    /// Whether it has been unnoticed for so long that it must have ended, also if nobody has looked since then.
    package func isOver(on date: Date) -> Bool { date.timeIntervalSince(end) > kind.maximumPause }

    /// Whether an observation belongs to the event, also after an interruption.
    fileprivate func goesOn(in observation: EventObservation, on date: Date) -> Bool {
        guard kind == observation.kind, date.timeIntervalSince(end) < 2 * kind.maximumPause else { return false }
        if aircraft.contains(where: { observation.includes($0.address) }) { return true }
        // Other helicopters arrive, or other aircraft fly into the disturbed area.
        return (kind == .circling && place.distance(to: observation.place) < 2)
            || (kind == .interference && place.distance(to: observation.place) < 100)
    }

    fileprivate mutating func update(with observation: EventObservation, on date: Date) {
        (place, end) = (observation.place, date)
        for track in observation.aircraft where !aircraft.contains(where: { $0.address == track.address }) {
            aircraft.append(Aircraft(track))
        }
    }
}

extension SkyEvent.Kind {
    /// How long it can be unnoticed until it is over.
    fileprivate var maximumPause: Seconds {
        switch self {
        case .rapidDescent, .goAround, .supersonic, .formation: 60
        case .circling: 180
        case .holding, .interference: 300
        // The aircraft may not be received for a while, and the emergency goes on.
        case .distress: 600
        // It can take twenty minutes until the next turn.
        case .refueling, .militaryLaps: 1200
        }
    }
}
