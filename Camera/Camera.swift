@preconcurrency import AVFoundation

/// The camera on the back of the device.
actor Camera {
    enum Failure: Error {
        case unavailable
        case notRunning
        case noPicture
    }

    nonisolated let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchSerialQueue(label: "camera")
    private let controls = CameraControls()
    /// `nil` until the camera has been used for the first time.
    private var lens: Lens?
    private var useCount = 0
    /// Knows how the user holds the device, also if the screen does not turn.
    private var rotation: AVCaptureDevice.RotationCoordinator?
    /// The output does not keep it alive.
    private var request: PictureRequest?

    // Starting a session blocks its thread, which the shared pool of Swift is not made for.
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// Runs the camera until the task is cancelled. There can be several uses at the same time.
    ///
    /// - Parameter onChange: Called with the lens, or with `nil` while something else needs the camera, for example a call with
    ///   video.
    func run(_ onChange: @MainActor (Lens?) -> Void) async throws {
        let lens = try self.lens ?? configure()
        useCount += 1
        repeat {
            // After an error of the system, the session has to start again.
            if !session.isRunning, !session.isInterrupted { session.startRunning() }
            await onChange(session.isRunning && !session.isInterrupted ? lens : nil)
        } while (try? await Task.sleep(for: .seconds(1))) != nil
        useCount -= 1
        stopIfUnused()
    }

    /// A picture that the user has just taken still needs the session.
    private func stopIfUnused() { if useCount == 0, request == nil { session.stopRunning() } }

    private func configure() throws -> Lens {
        // The devices with several lenses switch between them when the user zooms. The one with the most lenses is first.
        let device = AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera,
            ],
            mediaType: .video,
            position: .back
        ).devices.first
        guard let device else { throw Failure.unavailable }
        try addOutput(for: AVCaptureDeviceInput(device: device))
        // Only now, the device has the format of the preset. An aircraft is small, so every pixel counts.
        if let dimensions = device.activeFormat.supportedMaxPhotoDimensions.last {
            output.maxPhotoDimensions = dimensions
        }
        let lens = Lens(device)
        try lens.prepareForSky()
        // Swiping over the Camera Control zooms.
        if session.supportsControls {
            session.setControlsDelegate(controls, queue: queue)
            let zoom = AVCaptureSystemZoomSlider(device: device)
            if session.canAddControl(zoom) { session.addControl(zoom) }
        }
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        self.lens = lens
        return lens
    }

    private func addOutput(for input: AVCaptureDeviceInput) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Failure.unavailable }
        session.addInput(input)
        session.addOutput(output)
    }

    /// Returns the file of a new picture.
    func takePicture() async throws -> Data {
        // Without an active connection, the output would raise an exception.
        guard session.isRunning, let connection = output.connection(with: .video), connection.isActive else {
            throw Failure.notRunning
        }
        if let angle = rotation?.videoRotationAngleForHorizonLevelCapture,
            connection.isVideoRotationAngleSupported(angle)
        {
            connection.videoRotationAngle = angle
        }
        defer {
            request = nil
            stopIfUnused()
        }
        return try await withCheckedThrowingContinuation { continuation in
            let request = PictureRequest(continuation)
            self.request = request
            let settings = AVCapturePhotoSettings()
            settings.maxPhotoDimensions = output.maxPhotoDimensions
            output.capturePhoto(with: settings, delegate: request)
        }
    }
}

/// Receives a single picture.
private final class PictureRequest: NSObject, AVCapturePhotoCaptureDelegate {
    private let continuation: CheckedContinuation<Data, any Error>
    private var picture: Data?

    init(_ continuation: CheckedContinuation<Data, any Error>) { self.continuation = continuation }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: (any Error)?
    ) {
        picture = photo.fileDataRepresentation()
    }

    /// Is always called last, also after an error.
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: (any Error)?
    ) {
        if let picture {
            continuation.resume(returning: picture)
        } else {
            continuation.resume(throwing: error ?? Camera.Failure.noPicture)
        }
    }
}

/// The controls only work with a delegate, but the system slider needs nothing from it.
private final class CameraControls: NSObject, AVCaptureSessionControlsDelegate {
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}
}

/// All lenses of the camera together, which work like a single one.
///
/// `@unchecked`: The camera only changes the device before it hands out the lens. After that, only the main actor does.
struct Lens: @unchecked Sendable {
    private let device: AVCaptureDevice

    fileprivate init(_ device: AVCaptureDevice) { self.device = device }

    /// Half of the angle along the longer edge of the picture, in degrees.
    var halfFieldOfView: Double {
        let format = device.activeFormat
        let fieldOfView =
            device.isGeometricDistortionCorrectionEnabled
            ? format.geometricDistortionCorrectedVideoFieldOfView : format.videoFieldOfView
        return atan(tan(Double(fieldOfView) / 2 * .pi / 180) / device.videoZoomFactor) * 180 / .pi
    }

    func zoom(by factor: Double) throws {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        let available = device.minAvailableVideoZoomFactor...device.maxAvailableVideoZoomFactor
        // Beyond this one, there are only pixels to see.
        let range = device.activeFormat.systemRecommendedVideoZoomRange?.clamped(to: available) ?? available
        device.videoZoomFactor = min(max(device.videoZoomFactor * factor, range.lowerBound), range.upperBound)
    }

    /// Begins with the wide-angle lens, and does not focus on a branch or a window.
    fileprivate func prepareForSky() throws {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if device.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
            let factor = device.virtualDeviceSwitchOverVideoZoomFactors.first
        {
            device.videoZoomFactor = factor.doubleValue
        }
        if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .far }
    }
}
