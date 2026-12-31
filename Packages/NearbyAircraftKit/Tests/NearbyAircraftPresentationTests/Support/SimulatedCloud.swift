import Foundation
import NearbyAircraftTestKit

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

/// The groups of the friends as iCloud keeps them, for any number of simulated phones.
final class SimulatedCloud: Sendable {
    private struct Group {
        let link: URL
        var members: Set<String>
        var entries: [Entry: Data] = [:]

        mutating func removeEntries(of user: String) { entries = entries.filter { $0.key.user != user } }
    }

    private struct Entry: Hashable, Comparable {
        let user: String
        let name: String

        static func < (first: Entry, second: Entry) -> Bool {
            (first.user, first.name) < (second.user, second.name)
        }
    }

    /// The keys are the owners.
    private let groups = Locked<[String: Group]>([:])
    private let failure = Locked<FriendCloudError?>(nil)
    private let isLosingResponses = Locked(false)
    /// The owners of the groups that do not accept anything.
    private let fullGroups = Locked<Set<String>>([])
    private let shares = Locked(0)

    // MARK: Copies of the collection

    /// By the user, and then by the name of the copy.
    private let copies = Locked<[String: [String: Data]]>([:])
    /// Changes whenever a device has stored something.
    let copyRevision = AsyncCurrentValue(0)

    func collectionCopies(of user: String) -> [String: Data] { copies.value[user] ?? [:] }

    func setCollectionCopy(_ data: Data?, named name: String, of user: String) {
        copies.withLock { $0[user, default: [:]][name] = data }
        copyRevision.update { $0 += 1 }
    }

    // MARK: Requests

    /// What every request throws.
    var error: FriendCloudError? {
        get { failure.value }
        set { failure.withLock { $0 = newValue } }
    }

    /// Whether iCloud does what the phones want without them getting to know that.
    var losesResponses: Bool {
        get { isLosingResponses.value }
        set { isLosingResponses.withLock { $0 = newValue } }
    }

    /// How often an entry has been stored.
    var shareCount: Int { shares.value }

    func fillGroup(of owner: String) { fullGroups.withLock { _ = $0.insert(owner) } }

    /// Everything that a user can read, for each group.
    func groups(visibleTo user: String) -> [FriendGroup] {
        groups.value.filter { $0.value.members.contains(user) }.sorted { $0.key < $1.key }.map { owner, group in
            FriendGroup(id: owner, entries: group.entries.sorted { $0.key < $1.key }.map(\.value))
        }
    }

    func profiles(in owner: String) throws -> [FriendProfile] {
        try (groups.value[owner]?.entries ?? [:]).sorted { $0.key < $1.key }.map {
            try JSONDecoder().decode(FriendProfile.self, from: $0.value)
        }
    }

    /// What a user shares in all groups.
    func profiles(of user: String) throws -> [FriendProfile] {
        try groups.value.keys.sorted().flatMap { try profiles(in: $0) }.filter { $0.id == user }
    }

    /// Lets somebody join a group and share an entry.
    func add(_ entry: Data, of user: String, to owner: String) {
        groups.withLock { groups in
            groups[owner]?.members.insert(user)
            groups[owner]?.entries[Entry(user: user, name: "phone")] = entry
        }
    }

    /// Another version of the app can write anything.
    func replaceEntries(of user: String, with entry: Data) {
        groups.withLock { groups in
            for (owner, group) in groups {
                for key in group.entries.keys where key.user == user { groups[owner]?.entries[key] = entry }
            }
        }
    }

    /// Returns whether the link leads to a group.
    func open(_ link: URL, as user: String) -> Bool {
        groups.withLock { groups in
            guard let owner = groups.first(where: { $0.value.link == link })?.key else { return false }
            groups[owner]?.members.insert(user)
            return true
        }
    }

    /// iCloud on the phone of a user.
    struct Account: FriendCloud {
        let user: String
        let cloud: SimulatedCloud
        let clock: CoreClock

        private func waitForServer() async throws(FriendCloudError) {
            do {
                try await clock.sleep(for: 0.4)
            } catch {
                throw .unavailable("The request was cancelled.")
            }
            if let error = cloud.error { throw error }
        }

        private func respond() throws(FriendCloudError) {
            if cloud.losesResponses { throw .unavailable("The connection was lost.") }
        }

        func userID() async throws(FriendCloudError) -> String {
            try await waitForServer()
            return user
        }

        func groups() async throws(FriendCloudError) -> [FriendGroup] {
            try await waitForServer()
            return cloud.groups(visibleTo: user)
        }

        func share(_ entry: Data, as name: String, in group: FriendGroup.ID) async throws(FriendCloudError) {
            try await waitForServer()
            guard !cloud.fullGroups.value.contains(group) else { throw .isGroupFull }
            cloud.shares.withLock { $0 += 1 }
            cloud.groups.withLock { groups in
                guard groups[group]?.members.contains(user) == true else { return }
                groups[group]?.entries[Entry(user: user, name: name)] = entry
            }
            try respond()
        }

        func removeEntries() async throws(FriendCloudError) {
            try await waitForServer()
            cloud.groups.withLock { groups in
                for owner in groups.keys { groups[owner]?.removeEntries(of: user) }
            }
            try respond()
        }

        func invitation() async throws(FriendCloudError) -> URL {
            try await waitForServer()
            let link = cloud.groups.withLock { groups in
                let link = URL(filePath: "/share/\(UUID().uuidString)")
                let group = groups[user] ?? Group(link: link, members: [user])
                groups[user] = group
                return group.link
            }
            try respond()
            return link
        }

        func deleteGroup() async throws(FriendCloudError) {
            try await waitForServer()
            cloud.groups.withLock { $0[user] = nil }
            try respond()
        }

        func leave() async throws(FriendCloudError) {
            try await removeEntries()
            // In between, iCloud still accepts what the user shares.
            try await waitForServer()
            cloud.groups.withLock { groups in
                groups[user] = nil
                for owner in groups.keys { groups[owner]?.members.remove(user) }
            }
            try respond()
        }
    }
}
