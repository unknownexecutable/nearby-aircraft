import Foundation
import OSLog

extension PhoneServices {
    private var iCloud: NSUbiquitousKeyValueStore { .default }
    private static let prefix = "collection."

    var collectionCopies: [String: Data] {
        let values = iCloud.dictionaryRepresentation.compactMap { key, value -> (String, Data)? in
            guard key.hasPrefix(Self.prefix), let data = value as? Data else { return nil }
            return (String(key.dropFirst(Self.prefix.count)), data)
        }
        return Dictionary(uniqueKeysWithValues: values)
    }

    func setCollectionCopy(_ data: Data?, named name: String) {
        if let data {
            iCloud.set(data, forKey: Self.prefix + name)
        } else {
            iCloud.removeObject(forKey: Self.prefix + name)
        }
        // Otherwise, iOS could lose it if the app is terminated now, although the app remembers that it has stored it.
        iCloud.synchronize()
    }

    func observeCollectionCopies(_ onChange: () async -> Void) async {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: iCloud,
            queue: nil
        ) { notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
                Logger.app.error("The copies of the collection are too large for iCloud.")
            }
            continuation.yield()
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        // After an installation, this begins to load what is there.
        iCloud.synchronize()
        continuation.yield()
        for await _ in changes { await onChange() }
    }
}
