@preconcurrency import CloudKit
import NearbyAircraftPresentation
import OSLog

/// The groups of friends in iCloud. A group is a zone of records that its owner shares with everybody who has the link.
///
/// The own group is in the private database of the user, and those of friends appear in the shared database.
actor CloudKitFriends: FriendCloud {
    /// Without the capability of iCloud, the app would crash here. So it waits until the user wants to share something.
    private lazy var container = CKContainer.default()
    private var ownDatabase: CKDatabase { container.privateCloudDatabase }
    private var sharedDatabase: CKDatabase { container.sharedCloudDatabase }
    private var isSubscribed = false

    /// The zones of all groups have the same name, so the owner identifies them.
    private static func zone(of owner: String) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: "Friends", ownerName: owner)
    }

    private static let ownZone = zone(of: CKCurrentUserDefaultName)
    private static let recordType = "Entry"
    /// iCloud stores it encrypted, and only the members of the group can read it.
    private static let contentKey = "content"

    // MARK: Entries

    private struct Entry: Sendable {
        let id: CKRecord.ID
        let content: Data?
    }

    func userID() async throws(FriendCloudError) -> String {
        try await request { try await userRecordID().recordName }
    }

    private func userRecordID() async throws -> CKRecord.ID {
        try await container.promptly { try await $0.userRecordID() }
    }

    func groups() async throws(FriendCloudError) -> [FriendGroup] {
        try await request {
            var groups: [FriendGroup] = []
            for zone in try await zones() {
                groups.append(
                    FriendGroup(id: zone.ownerName, entries: try await entries(in: zone).compactMap(\.content))
                )
            }
            return groups
        }
    }

    func share(_ entry: Data, as name: String, in group: FriendGroup.ID) async throws(FriendCloudError) {
        do throws(FriendCloudError) {
            try await request {
                try await subscribe()
                let zone = Self.zone(of: group)
                let recordName = Self.recordNamePrefix(of: try await userRecordID()) + name
                try await database(of: zone).promptly { database in
                    let recordID = CKRecord.ID(recordName: recordName, zoneID: zone)
                    let record = CKRecord(recordType: Self.recordType, recordID: recordID)
                    record.encryptedValues[Self.contentKey] = entry
                    // Only this device writes it, so whatever is there is older.
                    let (results, _) = try await database.modifyRecords(
                        saving: [record],
                        deleting: [],
                        savePolicy: .allKeys
                    )
                    for result in results.values { _ = try result.get() }
                }
            }
        } catch {
            // The records take space in the iCloud of the one who has started the group.
            throw error == .isFull && group != CKCurrentUserDefaultName ? .isGroupFull : error
        }
    }

    /// The names of all entries of a user begin with it.
    private static func recordNamePrefix(of user: CKRecord.ID) -> String {
        // The name of a user can begin with an underscore, and that of a record cannot.
        "entry\(user.recordName)-"
    }

    func removeEntries() async throws(FriendCloudError) {
        try await request { for zone in try await zones() { try await removeEntries(in: zone) } }
    }

    private func removeEntries(in zone: CKRecordZone.ID) async throws {
        let prefix = Self.recordNamePrefix(of: try await userRecordID())
        for id in try await entries(in: zone).map(\.id) where id.recordName.hasPrefix(prefix) {
            try await delete(id, in: database(of: zone))
        }
    }

    private func delete(_ record: CKRecord.ID, in database: CKDatabase) async throws {
        try await database.promptly { _ = try await $0.deleteRecord(withID: record) }
    }

    private func database(of zone: CKRecordZone.ID) -> CKDatabase {
        zone.ownerName == CKCurrentUserDefaultName ? ownDatabase : sharedDatabase
    }

    private func zones() async throws -> [CKRecordZone.ID] {
        let (own, shared) = (ownDatabase, sharedDatabase)
        async let ownZones = own.promptly { try await $0.allRecordZones().map(\.zoneID) }
        async let sharedZones = shared.promptly { try await $0.allRecordZones().map(\.zoneID) }
        // The private database also has a default zone.
        return try await (ownZones + sharedZones).filter { $0.zoneName == Self.ownZone.zoneName }
    }

    private func entries(in zone: CKRecordZone.ID) async throws -> [Entry] {
        try await database(of: zone).promptly { database in
            var entries: [Entry] = []
            var token: CKServerChangeToken?
            var isComplete = false
            while !isComplete {
                let changes = try await database.recordZoneChanges(inZoneWith: zone, since: token)
                entries += changes.modificationResultsByID.values.compactMap { result in
                    guard let record = try? result.get().record else { return nil }
                    return Entry(id: record.recordID, content: record.encryptedValues[Self.contentKey] as? Data)
                }
                (token, isComplete) = (changes.changeToken, !changes.moreComing)
            }
            return entries
        }
    }

    /// Asks iCloud to wake the app up after a friend has shared something.
    private func subscribe() async throws {
        guard !isSubscribed else { return }
        // The name of a subscription has to be unique in the container, not only in its database.
        for (name, database) in [("own-group", ownDatabase), ("groups-of-friends", sharedDatabase)] {
            try await database.promptly { database in
                let subscription = CKDatabaseSubscription(subscriptionID: name)
                let notification = CKSubscription.NotificationInfo()
                notification.shouldSendContentAvailable = true
                subscription.notificationInfo = notification
                _ = try await database.save(subscription)
            }
        }
        isSubscribed = true
    }

    // MARK: Membership

    func invitation() async throws(FriendCloudError) -> URL {
        try await request {
            try await ownDatabase.promptly { database in
                _ = try await database.save(CKRecordZone(zoneID: Self.ownZone))
                let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: Self.ownZone)
                if let share = try? await database.record(for: shareID) as? CKShare, let link = share.url {
                    return link
                }
                let share = CKShare(recordZoneID: Self.ownZone)
                share[CKShare.SystemFieldKey.title] = "Nearby Aircraft"
                share.publicPermission = .readWrite
                guard let link = (try await database.save(share) as? CKShare)?.url else {
                    throw CKError(.serviceUnavailable)
                }
                return link
            }
        }
    }

    func deleteGroup() async throws(FriendCloudError) {
        try await request {
            // It would be an error to delete a zone that does not exist.
            guard try await zones().contains(Self.ownZone) else { return }
            try await deleteOwnZone()
        }
    }

    private func deleteOwnZone() async throws {
        try await ownDatabase.promptly { _ = try await $0.deleteRecordZone(withID: Self.ownZone) }
    }

    /// Joins the group of a friend after the user has opened the link.
    func join(_ invitation: CKShare.Metadata) async throws(FriendCloudError) {
        // The link can also be the one of the user, or one that they have opened before.
        guard invitation.participantRole != .owner, invitation.participantStatus != .accepted else { return }
        try await request { try await container.promptly { _ = try await $0.accept(invitation) } }
    }

    func leave() async throws(FriendCloudError) {
        try await request {
            for zone in try await zones() {
                if zone.ownerName == CKCurrentUserDefaultName {
                    try await deleteOwnZone()
                } else {
                    try await removeEntries(in: zone)
                    // Without the share, the group disappears from the database of the user.
                    let share = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
                    try await delete(share, in: sharedDatabase)
                }
            }
        }
    }

    // MARK: Errors

    private func request<Result: Sendable>(_ body: () async throws -> Result) async throws(FriendCloudError) -> Result {
        do {
            return try await body()
        } catch {
            Logger.app.notice("A request to iCloud has failed: \(String(describing: error), privacy: .public)")
            switch (error as? CKError)?.code {
            case .notAuthenticated, .managedAccountRestricted, .accountTemporarilyUnavailable: throw .noAccount
            case .quotaExceeded: throw .isFull
            default: throw .unavailable(String(describing: error))
            }
        }
    }
}

// While the app is in the background, iOS postpones requests with the default priority, and each of them may take a week. The user
// expects that the friends know at once what they have changed, also if they leave the app right after it.

extension CKOperation.Configuration {
    fileprivate static var prompt: CKOperation.Configuration {
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        return configuration
    }
}

extension CKDatabase {
    fileprivate func promptly<Result: Sendable>(
        _ body: @Sendable (CKDatabase) async throws -> Result
    ) async throws -> Result {
        try await configuredWith(configuration: .prompt, body: body)
    }
}

extension CKContainer {
    fileprivate func promptly<Result: Sendable>(
        _ body: @Sendable (CKContainer) async throws -> Result
    ) async throws -> Result {
        try await configuredWith(configuration: .prompt, body: body)
    }
}
