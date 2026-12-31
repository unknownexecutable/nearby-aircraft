import Foundation

/// A picture that the user has taken while the device was locked. The capture extension stores it for the app, which finds out what
/// is on it.
public struct LockedPicture: Sendable {
    /// What is known about it besides what it shows.
    public struct Details: Sendable, Codable {
        /// The rows of the rotation matrix of Core Motion, relative to magnetic north. Empty if they are unknown.
        public let attitude: [SIMD3<Double>]
        /// Half of the angle that the camera saw along the longer edge of the picture, in degrees.
        public let fieldOfView: Double
        public fileprivate(set) var isInPhotoLibrary = false

        public init(attitude: [SIMD3<Double>], fieldOfView: Double) {
            self.attitude = attitude
            self.fieldOfView = fieldOfView
        }
    }

    public let name: PictureName
    /// The file of the camera.
    private let file: URL
    /// `nil` if the extension has ended too early, or if it belongs to another version of the app.
    public private(set) var details: Details?

    private static let pictureExtension = "picture"
    private static let detailsExtension = "json"

    /// Stores a new picture.
    public init(_ picture: Data, takenAt date: Date, _ details: Details, in folder: URL) throws {
        name = PictureName(takenAt: date)
        file = folder.appending(path: name.text).appendingPathExtension(Self.pictureExtension)
        self.details = details
        try picture.write(to: file, options: .atomic)
        // The picture is worth more than the details.
        try? storeDetails()
    }

    private init?(_ file: URL) {
        guard let name = PictureName(file.deletingPathExtension().lastPathComponent) else { return nil }
        self.name = name
        self.file = file
        details = try? JSONDecoder().decode(Details.self, from: Data(contentsOf: detailsFile))
    }

    private var detailsFile: URL {
        file.deletingPathExtension().appendingPathExtension(Self.detailsExtension)
    }

    private func storeDetails() throws { try JSONEncoder().encode(details).write(to: detailsFile, options: .atomic) }

    /// Has to be called after the picture has been added to the photo library of the user. The app then does not do it again.
    public mutating func markAsSaved() throws {
        details?.isInPhotoLibrary = true
        try storeDetails()
    }

    /// Reads the file, which can have tens of megabytes. As it is `async`, this does not block the main thread.
    public func data() async throws -> Data { try Data(contentsOf: file) }

    // MARK: Handover

    /// Returns the pictures in a folder, the oldest one first.
    static func pictures(in folder: URL) throws -> [LockedPicture] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == pictureExtension }.compactMap(LockedPicture.init)
            .sorted { ($0.name.date, $0.name.text) < ($1.name.date, $1.name.text) }
    }

    /// Hands over the pictures in a folder one by one, and deletes each of them as soon as it has been accepted. So none of them has
    /// to wait for one that cannot be accepted. A picture only comes twice if the app ends in between.
    ///
    /// - Parameter accept: If it throws an error, the picture remains in the folder.
    /// - Returns: Whether all of them have been accepted. Then the folder is not needed any more.
    @MainActor
    public static func handOver(
        from folder: URL,
        to accept: (LockedPicture) async throws -> Void,
        onError: (any Error) -> Void
    ) async -> Bool {
        do {
            var isComplete = true
            for picture in try pictures(in: folder) {
                do {
                    try await accept(picture)
                } catch {
                    onError(error)
                    isComplete = false
                    continue
                }
                // If that is not possible, the whole folder is deleted later.
                for file in [picture.file, picture.detailsFile] { try? FileManager.default.removeItem(at: file) }
            }
            return isComplete
        } catch {
            onError(error)
            return false
        }
    }
}
