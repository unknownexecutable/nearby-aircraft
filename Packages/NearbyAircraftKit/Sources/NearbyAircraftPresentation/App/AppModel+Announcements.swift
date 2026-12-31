import Foundation
import NearbyAircraftCore

extension AppModel {
    // MARK: While the app is open

    /// Shows an announcement for some seconds, as soon as there is no other one.
    ///
    /// - Parameter onAppear: Is not called if the user leaves the app before.
    func show(_ announcement: Announcement, onAppear: () -> Void = {}) async {
        guard pendingAnnouncements.insert(announcement.id).inserted else { return }
        defer { pendingAnnouncements.remove(announcement.id) }
        while self.announcement != nil {
            guard (try? await clock.sleep(for: 0.5)) != nil else { return }
        }
        guard !Task.isCancelled else { return }
        self.announcement = announcement
        onAppear()
        // When the user leaves the app, it disappears at once.
        try? await clock.sleep(for: 6)
        if self.announcement?.id == announcement.id { self.announcement = nil }
    }

    /// Announces the types that are new in the collection.
    func announceCollectedTypes() async {
        var knownTypes: Set<ShortCode>?
        for await contents in core.collection.contents.values {
            guard let contents else { continue }
            let types = Set(contents.cards.keys)
            defer { knownTypes = types }
            guard let knownTypes else { continue }
            let newTypes = types.subtracting(knownTypes).filter { type in
                // The others come from another device of the user.
                contents.cards[type].map { abs($0.firstContact.date.timeIntervalSince(clock.date)) < 600 } ?? false
            }.compactMap(Atlas.bundled.aircraftType)
            guard !newTypes.isEmpty else { continue }
            await show(.newTypes(newTypes.sorted { ($0.dailyCount, $0.code) < ($1.dailyCount, $1.code) }))
        }
    }

    func announceExpectedViews() async {
        for await views in core.expectedViews.values {
            for view in views where isWorthAnnouncing(view) {
                await show(.expectedView(view)) { didAnnounce(view) }
            }
        }
    }

    /// Announces every event once, also if it goes on when the user opens the app again.
    func announceEvents() async {
        for await events in core.events.events.values {
            guard !isVisitingFriend, let location = core.observedLocation else { continue }
            let list = EventList(events, around: location)
            let known = Set(events.map(\.id))
            for event in list.current {
                let announced = services.value([SkyEvent.ID].self, for: .announcedEvents) ?? []
                guard let maximumDistance = event.kind.announcementDistance, !announced.contains(event.id),
                    list.place(of: event).distance <= maximumDistance,
                    // The announcements before it have taken some seconds, and the user can have left the app for some minutes.
                    core.events.events.value.contains(where: { $0.id == event.id && !$0.isOver(on: clock.date) })
                else { continue }
                await show(.event(event)) {
                    services.setValue(announced.filter(known.contains) + [event.id], for: .announcedEvents)
                }
            }
        }
    }

    func announceCrossings() async {
        var announced: Set<CelestialCrossing.ID> = []
        for await _ in core.scene.values {
            guard let scene = core.ownScene else { continue }
            for crossing in celestialCrossings(in: scene, after: clock.now)
            // The user needs some time to look up.
            where crossing.time > clock.now + 20 && !announced.contains(crossing.id) {
                await show(.crossing(crossing)) { announced.insert(crossing.id) }
            }
        }
    }

    /// The user has pushed the announcement away. The next one can appear.
    public func dismissAnnouncement() { announcement = nil }

    public func open(_ announcement: Announcement) {
        self.announcement = nil
        switch announcement {
        case .newTypes(let types):
            if types.count == 1 { page = .card(types[0].code) } else { show(.collection) }
        case .expectedView(let view): page = .aircraft(view.id)
        case .event(let event): page = event.aircraft.first.map { .aircraft($0.address) }
        case .crossing(let crossing): page = .aircraft(crossing.track.address)
        case .handoff(let handoff): page = .aircraft(handoff.handoff.aircraft)
        }
    }

    // MARK: Expected views

    /// The types that were announced today.
    private var announcedTypes: Set<ShortCode> {
        let days = services.value([ShortCode: LocalDay].self, for: .announcedTypes) ?? [:]
        return Set(days.filter { $0.value == today }.keys)
    }

    private var today: LocalDay { LocalDay(clock.date, in: core.environment.timeZone) }

    /// Whether an aircraft has a rare type that the user has not seen yet. Each type is only announced once a day.
    private func isWorthAnnouncing(_ view: UpcomingView) -> Bool {
        guard let seenTypes = core.collection.contents.value?.seenTypes,
            let type = Atlas.bundled.aircraftType(view.track.type), type.scarcity >= .rare,
            !seenTypes.contains(type.code),
            // After a pause of the app, the old expectations remain until the next look around.
            view.track.isCurrent(at: clock.now)
        else { return false }
        let announcedTypes = announcedTypes
        // At the beginning, there are many of them.
        return !announcedTypes.contains(type.code)
            && (type.scarcity == .veryRare || announcedTypes.count < Self.maximumRareTypeCountPerDay)
    }

    private func didAnnounce(_ view: UpcomingView) {
        let types = announcedTypes.union([view.track.type])
        services.setValue(Dictionary(uniqueKeysWithValues: types.map { ($0, today) }), for: .announcedTypes)
    }

    private static let maximumRareTypeCountPerDay = 3

    /// Notifies the user of what was found while the app is not open.
    func notifyOfExpectedViews() async {
        guard settings.announcesNewTypes else { return }
        for view in core.expectedViews.value where isWorthAnnouncing(view) {
            didAnnounce(view)
            await services.notify(of: view, at: clock.date(of: view.time))
        }
    }

    // MARK: Permission

    /// Asks for the permission after the user has turned on an announcement. Without it, the announcements are turned off again.
    func requestNotificationPermission() async {
        // The device does not accept a notification before the user has answered.
        guard await !services.requestNotificationPermission() else { return }
        isNotificationPermissionMissing = true
        settings.announcesNewTypes = false
        settings.announcesDay = false
    }
}
