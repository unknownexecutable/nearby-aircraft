import Foundation
import NearbyAircraftCore
import Observation

extension FriendProfile {
    /// From 0 to 1, which means a month without a gap.
    public var streakFraction: Double { min(1, Double(streak) / 30) }
}

/// What the user and their friends know of each other. As long as the user has not joined, the app shares nothing.
@MainActor @Observable
public final class FriendsModel {
    private struct Membership: Codable, Equatable {
        let id: FriendProfile.ID
        /// This device. The user can have others.
        var device = UUID()
        var name: String
        /// Whether the friends may see where the user is.
        var sharesPlace = false
        /// Whether they do at the moment.
        var isPlaceShared = false
        /// What the friends see of the user.
        var profile: FriendProfile?
        /// Whether the user wants to leave the groups. If iOS terminates the app before that has worked, the next launch goes on.
        var isLeaving = false
    }

    /// `nil` if the user has not joined.
    private var membership: Membership? {
        didSet { isMembershipStored = services.setValue(membership, for: .membership) }
    }
    @ObservationIgnored private var isMembershipStored = true
    /// Is called when the user has changed something that the app will forget when it is terminated.
    @ObservationIgnored var onUnstoredChange: () -> Void = {}
    /// Is called after every synchronization. iOS does not suspend the app before it returns.
    @ObservationIgnored var onSynchronization: () async -> Void = {}
    /// The friends without the user, as they were when iCloud was last available.
    public private(set) var friends: [FriendProfile] { didSet { services.setValue(friends, for: .friends) } }
    /// Why the latest attempt to reach the friends has failed.
    public private(set) var failure: FriendCloudError?
    /// Why the user has not become a member of the group to which a link led.
    public var invitationFailure: FriendCloudError?
    public private(set) var isJoining = false
    private let handoffLog: ObservedValue<HandoffLog.Contents>
    /// Those that iCloud has accepted.
    private var sharedHandoffs: Set<Handoff.ID> = []

    @ObservationIgnored private let core: AircraftCore
    @ObservationIgnored private let services: any DeviceServices
    @ObservationIgnored let isSynchronizing = AsyncCurrentValue(false)
    @ObservationIgnored private var isSynchronizationDue = false

    init(core: AircraftCore, services: any DeviceServices) {
        self.core = core
        self.services = services
        membership = services.value(Membership.self, for: .membership)
        friends = services.value([FriendProfile].self, for: .friends) ?? []
        handoffLog = ObservedValue(core.handoffs.contents, core.environment)
    }

    /// Has to be called when the storage was not available before.
    func readStorage() {
        membership = services.value(Membership.self, for: .membership)
        friends = services.value([FriendProfile].self, for: .friends) ?? []
    }

    private var cloud: any FriendCloud { services.friendCloud }
    private var date: Date { core.environment.clock.date }

    // MARK: Membership

    public var hasJoined: Bool { membership != nil }
    public var isLeaving: Bool { membership?.isLeaving ?? false }

    public var name: String {
        get { membership?.name ?? "" }
        set { membership?.name = newValue }
    }

    /// Has to be called when the user has finished typing a new name.
    public func shareName() {
        reportUnstoredChange()
        startSynchronization()
    }

    /// Whether the friends may see about where the user is, so that they can hand off aircraft.
    public var sharesPlace: Bool {
        get { membership?.sharesPlace ?? false }
        set {
            guard newValue != sharesPlace else { return }
            membership?.sharesPlace = newValue
            reportUnstoredChange()
            startSynchronization()
        }
    }

    /// Whether the friends still see the place although the user has turned that off, because iCloud was not available.
    public var isPlaceStillShared: Bool { membership.map { $0.isPlaceShared && !$0.sharesPlace } ?? false }

    public func join(as name: String) async {
        guard !isJoining else { return }
        isJoining = true
        defer { isJoining = false }
        do throws(FriendCloudError) {
            let id = try await cloud.userID()
            // If the user has deleted the app and installed it again, what it has shared before would stay forever, also the place.
            // Another device of the user shares its entry again as soon as it is awake.
            try await cloud.removeEntries()
            membership = Membership(id: id, name: name)
            reportUnstoredChange()
            await synchronize()
            // For the aircraft that friends hand off. Without it, they only appear in the app.
            _ = await services.requestNotificationPermission()
        } catch {
            failure = error
        }
    }

    /// Returns a link for the friends of the user.
    public func invitation() async throws(FriendCloudError) -> URL {
        let link = try await cloud.invitation()
        startSynchronization()
        return link
    }

    /// Replaces the group of the user by a new one with nobody in it, for example because strangers have got the link. Returns the
    /// new link.
    public func renewInvitation() async throws(FriendCloudError) -> URL {
        try await cloud.deleteGroup()
        return try await invitation()
    }

    /// Removes the user from all groups. If that fails, they are still a member.
    public func leave() async throws(FriendCloudError) {
        guard hasJoined, !isLeaving else { return }
        membership?.isLeaving = true
        // What arrives in the group of a friend while the user is leaving it would remain, and only the friend could remove it. So
        // this happens after a synchronization that is running, and instead of the next one.
        await synchronize()
        guard isLeaving, !isSynchronizing.value, let failure else { return }
        membership?.isLeaving = false
        throw failure
    }

    private func leaveGroups() async throws(FriendCloudError) {
        try await cloud.leave()
        (membership, friends, sharedHandoffs) = (nil, [], [])
        reportUnstoredChange()
    }

    /// Has to be called after the user has changed something.
    private func reportUnstoredChange() { if !isMembershipStored { onUnstoredChange() } }

    // MARK: Synchronization

    /// Reads what the friends share, and shares what is new about the user.
    public func synchronize() async {
        startSynchronization()
        await waitForSynchronization()
    }

    func waitForSynchronization() async {
        for await isRunning in isSynchronizing.values where !isRunning { return }
    }

    /// Does what ``synchronize()`` does, without waiting for the end. It goes on when the user leaves the app.
    func startSynchronization() {
        isSynchronizationDue = true
        // The one that is running does it again.
        guard hasJoined, !isSynchronizing.value else { return }
        isSynchronizing.send(true)
        let endBackgroundTask = services.beginBackgroundTask("Synchronize with friends")
        core.environment.startMainTask { [self] in
            while isSynchronizationDue, let membership {
                isSynchronizationDue = false
                do throws(FriendCloudError) {
                    if membership.isLeaving {
                        try await leaveGroups()
                    } else {
                        try await synchronize(as: membership.id)
                    }
                    failure = nil
                } catch {
                    failure = error
                }
                await onSynchronization()
            }
            isSynchronizing.send(false)
            endBackgroundTask()
        }
    }

    private func synchronize(as id: FriendProfile.ID) async throws(FriendCloudError) {
        let groups = try await cloud.groups().map { group in
            // An entry from another version of the app can have a form that is not supported.
            let profiles = group.entries.compactMap { try? JSONDecoder().decode(FriendProfile.self, from: $0) }
            return Group(id: group.id, profiles: profiles)
        }
        let profiles = Dictionary(grouping: groups.flatMap(\.profiles), by: \.id)
        await receive(profiles.filter { $0.key != id }.values.compactMap(FriendProfile.merging))
        try await share(with: groups, own: profiles[id] ?? [])
    }

    private struct Group {
        let id: FriendGroup.ID
        let profiles: [FriendProfile]
    }

    private func receive(_ friends: [FriendProfile]) async {
        let friends = friends.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        if friends != self.friends { self.friends = friends }
        do {
            try await core.handoffs.complete(Set(friends.flatMap(\.takenHandoffs)))
        } catch {
            core.environment.logError("A completed handoff cannot be stored: \(error)")
        }
    }

    /// Shares what has changed since the last time with each group.
    ///
    /// - Parameter own: What the devices of the user have shared until now.
    private func share(with groups: [Group], own: [FriendProfile]) async throws(FriendCloudError) {
        guard let (id, device) = membership.map({ ($0.id, $0.device) }), let profile = await makeProfile() else {
            return
        }
        membership?.profile = FriendProfile.merging(own.filter { $0.device != device } + [profile])
        var isPlaceShared = false
        var sharedHandoffs: Set<Handoff.ID> = []
        var failure: FriendCloudError?
        for group in groups {
            var new = profile
            // A handoff tells where the recipient is. Members who do not know the recipient should not learn that.
            new.handoffs.removeAll { handoff in !group.profiles.contains { $0.id == handoff.recipient } }
            var shared = group.profiles.first { $0.id == id && $0.device == device }
            // There is nothing in a profile that cannot be encoded.
            if new != shared, let entry = try? JSONEncoder().encode(new) {
                if new.place != nil {
                    // Even if the app never gets a response, iCloud can have stored it.
                    isPlaceShared = true
                    membership?.isPlaceShared = true
                }
                do throws(FriendCloudError) {
                    try await cloud.share(entry, as: device.uuidString, in: group.id)
                    shared = new
                } catch {
                    // The other groups can still accept it.
                    failure = error
                }
            }
            if shared?.place != nil { isPlaceShared = true }
            sharedHandoffs.formUnion(shared?.handoffs.map(\.id) ?? [])
        }
        membership?.isPlaceShared = isPlaceShared
        self.sharedHandoffs = sharedHandoffs
        if let failure { throw failure }
    }

    /// Returns `nil` if the collection is not available.
    private func makeProfile() async -> FriendProfile? {
        guard let membership else { return nil }
        let name = membership.name.trimmingCharacters(in: .whitespaces)
        return await core.profile(
            membership.id,
            on: membership.device,
            // The user may be typing a new one.
            name: name.isEmpty ? membership.profile?.name ?? "" : name,
            sharesPlace: membership.sharesPlace
        )
    }

    // MARK: Ranking

    public struct Standing: Sendable, Identifiable {
        public let profile: FriendProfile
        /// Friends with the same number of points have the same rank.
        public let rank: Int
        /// The points since Monday.
        public let points: Int
        /// The points compared with those of the first one, from 0 to 1.
        public let share: Double
        /// The rarest type since Monday.
        public let bestFind: AircraftType?
        public let isUser: Bool

        public var id: FriendProfile.ID { profile.id }
    }

    /// The user and their friends, the one with the most points this week first.
    public var standings: [Standing] {
        let week = LocalDay(date, in: core.environment.timeZone).week
        let profiles = [membership?.profile].compactMap(\.self) + friends
        let points = profiles.map { $0.points(inWeek: week) }
        let highest = max(1, points.max() ?? 1)
        return zip(profiles, points).map { profile, own in
            let finds = profile.finds.filter { $0.day.week == week }.compactMap { Atlas.bundled.aircraftType($0.type) }
            return Standing(
                profile: profile,
                rank: 1 + points.count { $0 > own },
                points: own,
                share: Double(own) / Double(highest),
                bestFind: finds.min { ($0.dailyCount, $0.code) < ($1.dailyCount, $1.code) },
                isUser: profile.id == membership?.id
            )
        }.sorted { ($0.rank, $0.profile.name, $0.id) < ($1.rank, $1.profile.name, $1.id) }
    }

    /// How the user compares with the friend next to them this week.
    public struct Race: Sendable, Equatable {
        public let rival: String
        /// How many points the user has more. Negative if they are behind.
        public let lead: Int
        /// Including today.
        public let remainingDays: Int
    }

    /// `nil` without friends.
    public var race: Race? {
        let standings = standings
        guard let user = standings.first(where: \.isUser),
            // The next one to overtake, or the one who follows.
            let rival = standings.last(where: { $0.points > user.points }) ?? standings.first(where: { !$0.isUser })
        else { return nil }
        return Race(
            rival: rival.profile.name,
            lead: user.points - rival.points,
            remainingDays: LocalDay(date, in: core.environment.timeZone).remainingDaysInWeek
        )
    }

    // MARK: News

    /// The types that a friend has found on one day.
    public struct News: Sendable, Identifiable {
        public let friend: FriendProfile
        fileprivate let day: LocalDay
        /// Noon on that day.
        public let date: Date
        /// The rarest one is first.
        public let types: [AircraftType]

        public var id: String { "\(friend.id) \(day.number)" }
    }

    /// What the friends have found in the last seven days, the latest first.
    public var news: [News] {
        let timeZone = core.environment.timeZone
        let oldestDay = LocalDay(date, in: timeZone).advanced(by: -6)
        return friends.flatMap { friend in
            Dictionary(grouping: friend.finds.filter { $0.day >= oldestDay }, by: \.day).map { day, finds in
                News(
                    friend: friend,
                    day: day,
                    date: day.noon(in: timeZone),
                    types: finds.compactMap { Atlas.bundled.aircraftType($0.type) }
                        .sorted { ($0.dailyCount, $0.code) < ($1.dailyCount, $1.code) }
                )
            }
        }.sorted { ($0.day, $0.friend.name, $0.id) > ($1.day, $1.friend.name, $1.id) }
    }

    // MARK: Handoffs

    /// A friend who can soon see an aircraft that the user sees now.
    public struct Recipient: Sendable, Identifiable {
        public let friend: FriendProfile
        public let view: UpcomingView

        public var id: FriendProfile.ID { friend.id }
    }

    /// An aircraft that a friend has handed off to the user.
    public struct IncomingHandoff: Sendable, Identifiable {
        public let handoff: Handoff
        public let sender: FriendProfile

        public var id: Handoff.ID { handoff.id }
    }

    /// Returns the friends to whom an aircraft flies, the next one first.
    public func recipients(of aircraft: AircraftAddress) async -> [Recipient] {
        var recipients: [Recipient] = []
        for friend in friends {
            guard let view = await core.upcomingView(of: aircraft, for: friend) else { continue }
            recipients.append(Recipient(friend: friend, view: view))
        }
        return recipients.sorted { ($0.view.time, $0.id) < ($1.view.time, $1.id) }
    }

    /// An aircraft that the user can hand off now.
    public struct Offer: Sendable, Identifiable {
        public let track: Track
        /// The friends to whom it flies, the next one first.
        public let recipients: [Recipient]

        public var id: AircraftAddress { track.address }
    }

    /// Aircraft that fly to none of the friends, and when that was found out. Their routes are not asked for again all the time.
    @ObservationIgnored private var aircraftWithoutRecipients: [AircraftAddress: Timestamp] = [:]

    /// Returns the aircraft around the user that fly to a friend on the ``dial(units:)``, those in view first, and then the rarest.
    public func offers() async -> [Offer] {
        guard let scene = core.ownScene else { return [] }
        let now = core.environment.clock.now
        aircraftWithoutRecipients = aircraftWithoutRecipients.filter { now - $0.value < 600 }
        let places = FriendsDial.closestPlaces(of: friends, to: core.ownLocation)
        let candidates = scene.flights
            .filter { flight in
                aircraftWithoutRecipients[flight.id] == nil && !isHandedOff(flight.id)
                    && places.contains { $0.friend.isAhead(of: flight.track) }
            }
            .map { flight in
                let dailyCount = Atlas.bundled.aircraftType(flight.track.type)?.dailyCount ?? .infinity
                return (track: flight.track, order: (scene.isInView(flight, at: now) ? 0 : 1, dailyCount, flight.id))
            }
            .sorted { $0.order < $1.order }
        var offers: [Offer] = []
        // The app has to ask a server for the route of each of them.
        for (track, _) in candidates.prefix(6) {
            let recipients = await recipients(of: track.address).filter { recipient in
                places.contains { $0.id == recipient.id }
            }
            if recipients.isEmpty {
                aircraftWithoutRecipients[track.address] = now
            } else {
                offers.append(Offer(track: track, recipients: recipients))
            }
        }
        // In the meantime, the user can have handed one off.
        return offers.filter { !isHandedOff($0.id) }
    }

    /// Aircraft that the user has just handed off, until this is stored.
    @ObservationIgnored private var pendingHandoffs: Set<AircraftAddress> = []

    private func isHandedOff(_ aircraft: AircraftAddress) -> Bool {
        pendingHandoffs.contains(aircraft) || friends.contains { handoffState(of: aircraft, to: $0) != nil }
    }

    /// The friends who share their area, around the user.
    public func dial(units: UnitSystem) -> FriendsDial {
        FriendsDial(of: friends, around: core.ownLocation, units: units)
    }

    /// How far something is that the user has handed off.
    public enum HandoffState: Sendable {
        /// iCloud has not accepted it yet.
        case waiting
        /// The friend can see it.
        case shared
    }

    /// Returns `nil` if the user has not handed off the aircraft to the friend.
    public func handoffState(of aircraft: AircraftAddress, to friend: FriendProfile) -> HandoffState? {
        let handoffs = handoffLog.value.sent.filter {
            $0.aircraft == aircraft && $0.recipient == friend.id && $0.isCurrent(at: date)
        }
        guard !handoffs.isEmpty else { return nil }
        return handoffs.contains { sharedHandoffs.contains($0.id) } ? .shared : .waiting
    }

    public func handOff(to recipient: Recipient) async throws {
        pendingHandoffs.insert(recipient.view.id)
        defer { pendingHandoffs.remove(recipient.view.id) }
        try await core.handOff(recipient.view, to: recipient.friend)
        await synchronize()
    }

    /// The aircraft that the user can take over, the next one first.
    public var incomingHandoffs: [IncomingHandoff] {
        friends.flatMap { friend in
            friend.handoffs.filter {
                $0.recipient == membership?.id && $0.isCurrent(at: date) && handoffLog.value.taken[$0.id] == nil
            }.map { IncomingHandoff(handoff: $0, sender: friend) }
        }.sorted { ($0.handoff.viewDate, $0.id.uuidString) < ($1.handoff.viewDate, $1.id.uuidString) }
    }

    /// Completes the handoffs of an aircraft that the user has seen.
    ///
    /// - Returns: The friends who have handed it off.
    func takeOver(_ aircraft: AircraftAddress) async -> [FriendProfile] {
        let handoffs = incomingHandoffs.filter { $0.handoff.aircraft == aircraft }
        do {
            for handoff in handoffs { try await core.handoffs.take(handoff.id) }
        } catch {
            core.environment.logError("The handoff cannot be stored: \(error)")
        }
        return handoffs.map(\.sender)
    }
}
