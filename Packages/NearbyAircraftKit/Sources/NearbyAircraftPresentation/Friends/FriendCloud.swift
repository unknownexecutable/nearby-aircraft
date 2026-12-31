import Foundation

/// The storage that friends share with each other. The app uses iCloud, and the tests a simulated one.
///
/// A user can have a group of their own and be in the groups of others. In every group, everybody can read all entries and
/// write their own ones.
public protocol FriendCloud: Sendable {
    /// The user, who has the same name on all of their devices.
    func userID() async throws(FriendCloudError) -> String
    func groups() async throws(FriendCloudError) -> [FriendGroup]
    /// Stores an entry of the user, in place of the one with the same name.
    func share(_ entry: Data, as name: String, in group: FriendGroup.ID) async throws(FriendCloudError)
    /// Deletes what all devices of the user have shared.
    func removeEntries() async throws(FriendCloudError)
    /// Returns a link with which others can join the group of the user. The first time, this creates the group.
    func invitation() async throws(FriendCloudError) -> URL
    /// Deletes the group of the user. Its link does not work any more.
    func deleteGroup() async throws(FriendCloudError)
    /// Deletes the group of the user and the entries of the user in all others.
    func leave() async throws(FriendCloudError)
}

/// What everybody in a group shares, the user included.
public struct FriendGroup: Sendable, Identifiable {
    public let id: String
    let entries: [Data]

    public init(id: String, entries: [Data]) { (self.id, self.entries) = (id, entries) }
}

public enum FriendCloudError: Error, Equatable {
    /// The user has not signed in to iCloud, or does not allow the app to use it.
    case noAccount
    /// The user has no space left in iCloud.
    case isFull
    /// The friend who has started a group has no space left in iCloud.
    case isGroupFull
    /// Another attempt later may work.
    case unavailable(String)
}

/// Why the app has to look at the groups again.
public enum FriendsChange: Sendable {
    /// A friend has shared something.
    case entries
    /// The user has followed a link to the group of a friend, and is a member now unless there was an error.
    case invitation(FriendCloudError?)
}
