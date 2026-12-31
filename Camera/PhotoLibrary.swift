import Photos

/// The photo library of the user, to which the app only adds.
enum PhotoLibrary {
    /// Whether the app may add pictures without asking the user.
    static var isAllowed: Bool { PHPhotoLibrary.authorizationStatus(for: .addOnly) == .authorized }

    /// Asks the user if necessary.
    static func requestPermission() async -> Bool {
        await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized
    }

    static func add(_ picture: Data) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: picture, options: nil)
        }
    }
}
