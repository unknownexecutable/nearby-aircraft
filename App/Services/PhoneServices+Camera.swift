import AVFoundation
import Foundation
import ImageIO
import LockedCameraCapture
import NearbyAircraftCapture
import NearbyAircraftCore
import NearbyAircraftPresentation
import OSLog
import UIKit

extension PhoneServices {
    /// Twice as large as the place on a card, so that it is sharp.
    private nonisolated static let previewSize = 1200

    func runCamera(_ onChange: (CameraState) -> Void) async {
        guard await AVCaptureDevice.requestAccess(for: .video) else { return onChange(.denied) }
        do {
            try await camera.run { lens in
                if let lens { self.lens = lens }
                onChange(lens == nil ? .unavailable : .on)
            }
        } catch {
            Logger.app.error("The camera cannot be used: \(String(describing: error), privacy: .public)")
            onChange(.unavailable)
        }
    }

    var cameraFieldOfView: Degrees? { lens?.halfFieldOfView }

    func zoomCamera(by factor: Double) {
        Task {
            do {
                try await camera.zoom(by: factor)
            } catch {
                Logger.app.notice("The camera cannot zoom: \(String(describing: error), privacy: .public)")
            }
        }
    }

    func takePicture() async throws -> Data { try await camera.takePicture() }

    /// This takes some time, and `async` lets it run outside of the main thread.
    nonisolated func makePreview(of picture: Data) async throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.previewSize,
        ]
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let preview = UIImage(cgImage: image).jpegData(compressionQuality: 0.8)
        else { throw Camera.Failure.noPicture }
        return preview
    }

    func requestPhotoLibraryPermission() async -> Bool { await PhotoLibrary.requestPermission() }

    func addToPhotoLibrary(_ picture: Data) async throws { try await PhotoLibrary.add(picture) }

    // MARK: Pictures of the capture extension

    func observeLockedPictures(_ onPicture: (LockedPicture) async throws -> Void) async {
        let updates = AsyncStream(from: {
            LockedCameraCaptureManager.shared.sessionContentUpdates.map { update -> [URL] in
                switch update {
                case .initial(let folders): folders
                case .added(let folder): [folder]
                case .removed: []
                @unknown default: []
                }
            }
        })
        for await folders in updates { for folder in folders { await receivePictures(in: folder, onPicture) } }
    }

    private func receivePictures(in folder: URL, _ onPicture: (LockedPicture) async throws -> Void) async {
        let isComplete = await LockedPicture.handOver(from: folder, to: onPicture) { error in
            Logger.app.error("A picture cannot be received: \(String(describing: error), privacy: .public)")
        }
        // Otherwise, iOS reports the folder again when the user opens the app the next time.
        guard isComplete else { return }
        do {
            try await LockedCameraCaptureManager.shared.invalidateSessionContent(at: folder)
        } catch {
            Logger.app.error("A folder cannot be deleted: \(String(describing: error), privacy: .public)")
        }
    }
}
