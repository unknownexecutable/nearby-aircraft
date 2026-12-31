import Foundation

/// A folder that is deleted together with this object, or at the end of the process.
package final class TemporaryFolder: Sendable {
    /// Contains the folders of all tests. A simulated phone and its app refer to each other, so nothing releases theirs.
    private static let parent: URL = {
        atexit { try? FileManager.default.removeItem(at: TemporaryFolder.parent) }
        let name = "NearbyAircraftTests-\(ProcessInfo.processInfo.processIdentifier)"
        return URL.temporaryDirectory.appending(path: name, directoryHint: .isDirectory)
    }()

    package let url = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    package init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }

    private var hiddenURL: URL { url.appendingPathExtension("hidden") }

    deinit {
        // A folder that is left over does no harm.
        for url in [url, hiddenURL] { try? FileManager.default.removeItem(at: url) }
    }

    /// Makes the files unavailable, as they are before the first unlock of a phone, or available again.
    package func setAvailable(_ isAvailable: Bool) throws {
        try FileManager.default.moveItem(at: isAvailable ? hiddenURL : url, to: isAvailable ? url : hiddenURL)
    }

    package func path(_ name: String) -> String { url.appending(path: name).path(percentEncoded: false) }
}
