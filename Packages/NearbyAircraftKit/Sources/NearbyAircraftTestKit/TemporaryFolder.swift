import Foundation

/// A folder that is deleted together with this object.
package final class TemporaryFolder: Sendable {
    package let url = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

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
