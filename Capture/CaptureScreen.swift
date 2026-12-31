import AVKit
import CoreMotion
@preconcurrency import LockedCameraCapture
import NearbyAircraftCapture
import OSLog
import SwiftUI

struct CaptureScreen: View {
    let session: LockedCameraCaptureSession
    @State private var camera = Camera()
    @State private var lens: Lens?
    @State private var motion = CMMotionManager()
    @State private var isTakingPicture = false
    @State private var hasPicture = false
    /// What does not work at the moment.
    @State private var problem: LocalizedStringKey?

    private static let logger = Logger(subsystem: "NearbyAircraft", category: "capture")

    var body: some View {
        Color.black
            .overlay { if lens != nil { CameraPreview(camera: camera) } }
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                VStack(spacing: 24) {
                    if let problem { Text(problem).font(.footnote).padding().glassEffect() }
                    if hasPicture {
                        Button {
                            Task { await openApp() }
                        } label: {
                            Text("Which aircraft is it?").foregroundStyle(.black)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.white)
                    }
                    Button("Take a photo", systemImage: "camera.shutter.button") { takePicture() }
                        .labelStyle(.iconOnly)
                        .font(.largeTitle)
                        .buttonStyle(.glass)
                        .disabled(lens == nil)
                }
                // Opening the app ends the extension, which may still be storing a picture.
                .disabled(isTakingPicture)
                .padding()
            }
            .onCameraCaptureEvent { event in if event.phase == .ended { takePicture() } }
            .task {
                motion.startDeviceMotionUpdates(using: .xMagneticNorthZVertical)
                do {
                    try await camera.run { setLens($0) }
                } catch {
                    Self.logger.error("The camera cannot be used: \(String(describing: error), privacy: .public)")
                    setLens(nil)
                }
            }
    }

    private func setLens(_ lens: Lens?) {
        if lens == nil {
            problem = "The camera is not available at the moment."
        } else if self.lens == nil {
            problem = nil
        }
        self.lens = lens
    }

    private func takePicture() {
        guard !isTakingPicture, let lens else { return }
        isTakingPicture = true
        problem = nil
        let date = Date.now
        let details = LockedPicture.Details(
            attitude: motion.deviceMotion?.attitude.rows ?? [],
            fieldOfView: lens.halfFieldOfView
        )
        let endActivity = Self.beginActivity("Store a picture")
        Task {
            defer {
                isTakingPicture = false
                endActivity()
            }
            do {
                let data = try await camera.takePicture()
                // First here, so that nothing can happen to it.
                var picture = try LockedPicture(data, takenAt: date, details, in: session.sessionContentURL)
                hasPicture = true
                await save(data, of: &picture)
            } catch {
                Self.logger.error("The picture has failed: \(String(describing: error), privacy: .public)")
                problem = "The photo could not be taken."
            }
        }
    }

    /// Adds a picture to the photo library of the user. If that is not possible, the app tries it again.
    private func save(_ data: Data, of picture: inout LockedPicture) async {
        guard PhotoLibrary.isAllowed else { return }
        do {
            try await PhotoLibrary.add(data)
            try picture.markAsSaved()
        } catch {
            Self.logger.error("The picture is not in the library: \(String(describing: error), privacy: .public)")
        }
    }

    /// Asks iOS to let the extension run until the result is called, even if the user turns the screen off.
    private nonisolated static func beginActivity(_ reason: String) -> () -> Void {
        let end = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: reason) { hasExpired in
            // iOS calls this on a thread of its own, and a second time when the first call has taken too long.
            if hasExpired { end.signal() } else { end.wait() }
        }
        return { end.signal() }
    }

    /// Asks the user to unlock the device.
    private func openApp() async {
        do {
            try await session.openApplication(for: NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture))
        } catch {
            Self.logger.notice("The app cannot be opened: \(String(describing: error), privacy: .public)")
        }
    }
}

extension CMAttitude {
    fileprivate var rows: [SIMD3<Double>] {
        let matrix = rotationMatrix
        return [
            SIMD3(matrix.m11, matrix.m12, matrix.m13), SIMD3(matrix.m21, matrix.m22, matrix.m23),
            SIMD3(matrix.m31, matrix.m32, matrix.m33),
        ]
    }
}
