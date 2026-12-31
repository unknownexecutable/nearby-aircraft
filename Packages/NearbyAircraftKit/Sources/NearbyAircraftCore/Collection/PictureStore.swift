import Foundation
import NearbyAircraftCapture

/// Keeps the files of the camera until they are in the photo library of the user. That can take a moment, or be impossible because
/// the user does not allow it or because there is no space left.
package actor PictureStore {
    private let folder: URL

    private static let pictureExtension = "picture"
    private static let incompleteExtension = "incomplete"

    init(folder: URL) { self.folder = folder }

    private func file(_ name: PictureName, _ pathExtension: String = pictureExtension) -> URL {
        folder.appending(path: name.text).appendingPathExtension(pathExtension)
    }

    package func add(_ picture: Data, _ name: PictureName) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A picture from the Lock Screen can come again if the app has ended too early.
        guard !FileManager.default.fileExists(atPath: file(name).path) else { return }
        // The app can end at any moment, so the picture only gets its name when it is complete.
        let incompleteFile = file(name, Self.incompleteExtension)
        do {
            try picture.write(to: incompleteFile)
            try FileManager.default.moveItem(at: incompleteFile, to: file(name))
        } catch {
            // On a full device, every attempt would take more space.
            try? FileManager.default.removeItem(at: incompleteFile)
            throw error
        }
    }

    /// The oldest one is first.
    package func pictures() throws -> [PictureName] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        // An earlier launch has ended before they were complete.
        for file in files where file.pathExtension == Self.incompleteExtension {
            try? FileManager.default.removeItem(at: file)
        }
        return files.filter { $0.pathExtension == Self.pictureExtension }
            .compactMap { PictureName($0.deletingPathExtension().lastPathComponent) }
            .sorted { ($0.date, $0.text) < ($1.date, $1.text) }
    }

    package func data(of picture: PictureName) throws -> Data { try Data(contentsOf: file(picture)) }

    package func remove(_ picture: PictureName) throws {
        // The user can have deleted it while the photo library was accepting it.
        guard FileManager.default.fileExists(atPath: file(picture).path) else { return }
        try FileManager.default.removeItem(at: file(picture))
    }
}
