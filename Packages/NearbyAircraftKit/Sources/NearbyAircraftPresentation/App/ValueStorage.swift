import Foundation
import Synchronization

public enum StorageKey: String, Sendable, CaseIterable {
    case settings
    case hasFinishedWelcome
    /// The identifiers of the alerts of which the user was notified.
    case notifiedAlerts
    case lastLiveActivity
    /// The day on which each type was last announced.
    case announcedTypes
    /// How the user takes part in the groups of their friends.
    case membership
    case friends
    /// The identifiers of the handoffs of which the user was told.
    case announcedHandoffs
    case announcedEvents
    /// What this installation of the app knows of the copies of the collection in iCloud.
    case collectionCopies
}

/// Small values that the app needs at once when it is launched, each in a file.
///
/// iOS can launch the app before the user has unlocked the device for the first time since its start. `UserDefaults` would look
/// empty then, as if the user had never opened the app.
public final class ValueStorage: Sendable {
    private let folder: URL
    private let write: @Sendable (Data, URL) throws -> Void
    /// What could not be written because the device is full. Without it, the app would notify the user of the same alerts again and
    /// again.
    private let unwrittenValues = Mutex<[StorageKey: Data]>([:])

    /// - Parameter folder: Is created if necessary.
    public convenience init(in folder: URL) { self.init(in: folder) { try $0.write(to: $1, options: .atomic) } }

    init(in folder: URL, write: @escaping @Sendable (_ data: Data, _ file: URL) throws -> Void) {
        self.folder = folder
        self.write = write
        // If this fails, reading and writing report it.
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(for key: StorageKey) -> URL { folder.appending(path: "\(key.rawValue).json") }

    /// Returns `nil` if nothing was stored.
    public func data(for key: StorageKey) throws -> Data? {
        try unwrittenValues.withLock { $0[key] } ?? writtenData(for: key)
    }

    private func writtenData(for key: StorageKey) throws -> Data? {
        do {
            return try Data(contentsOf: file(for: key))
        } catch CocoaError.fileReadNoSuchFile where FileManager.default.fileExists(atPath: folder.path) {
            return nil
        }
    }

    public func setData(_ data: Data, for key: StorageKey) throws {
        try unwrittenValues.withLock { values in
            do {
                try write(data, file(for: key))
                values[key] = nil
            } catch {
                // Before the first unlock, this throws as well. Then the old value must remain.
                _ = try writtenData(for: key)
                values[key] = data
                throw error
            }
        }
    }

    /// Writes what could not be written until now.
    public func writeRemainingValues() throws {
        try unwrittenValues.withLock { values in
            var failure: (any Error)?
            for (key, data) in values {
                do {
                    try write(data, file(for: key))
                    values[key] = nil
                } catch {
                    // There may still be enough space for a smaller one.
                    failure = error
                }
            }
            if let failure { throw failure }
        }
    }
}

extension DeviceServices {
    /// Returns `nil` if there is no value, or if another version of the app has stored it in a form that is not supported.
    func value<Value: Decodable>(_ type: Value.Type, for key: StorageKey) -> Value? {
        (try? data(for: key)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// Returns whether the value has been stored, like ``setData(_:for:)``.
    @discardableResult
    func setValue(_ value: some Encodable, for key: StorageKey) -> Bool {
        // The only values that cannot be encoded are infinite numbers. Then the old value remains.
        guard let data = try? JSONEncoder().encode(value) else { return false }
        return setData(data, for: key)
    }
}
