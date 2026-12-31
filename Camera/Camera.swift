@preconcurrency import AVFoundation
import QuartzCore
import Synchronization

/// The camera on the back of the device.
actor Camera {
    enum Failure: Error {
        case unavailable
        case notRunning
        case noPicture
    }

    /// AVFoundation allows the preview to use it on another thread.
    nonisolated(unsafe) let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchSerialQueue(label: "camera")
    private let controls = CameraControls()
    /// `nil` until the camera has been used for the first time.
    private var lens: Lens?
    private var useCount = 0
    private var horizon: Horizon?
    /// The output does not keep them alive.
    private var requests: [Int64: PictureRequest] = [:]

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
    private func stopIfUnused() { if useCount == 0, requests.isEmpty { session.stopRunning() } }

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
        // Another app can hold on to the device. The picture then begins with another lens, but it begins.
        try? device.prepareForSky()
        let lens = Lens(device)
        // Swiping over the Camera Control zooms.
        if session.supportsControls {
            session.setControlsDelegate(controls, queue: queue)
            let zoom = AVCaptureSystemZoomSlider(device: device)
            if session.canAddControl(zoom) { session.addControl(zoom) }
        }
        horizon = Horizon(of: device)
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

    /// Zooms all lenses together. Changing the device can take a moment, so this is not for the main thread.
    func zoom(by factor: Double) throws { try lens?.zoom(by: factor) }

    /// Takes the session away from a layer that is no longer on the screen.
    ///
    /// This waits until the session has started or stopped. If the main thread let go of the layer, closing the page would
    /// freeze the app for that long.
    func disconnect(_ preview: AVCaptureVideoPreviewLayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.session = nil
        CATransaction.commit()
    }

    /// Returns the file of a new picture.
    func takePicture() async throws -> Data {
        // Without an active connection, the output would raise an exception.
        guard session.isRunning, let connection = output.connection(with: .video), connection.isActive else {
            throw Failure.notRunning
        }
        if let angle = horizon?.angle, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        let settings = AVCapturePhotoSettings()
        settings.maxPhotoDimensions = output.maxPhotoDimensions
        let id = settings.uniqueID
        defer {
            requests[id] = nil
            stopIfUnused()
        }
        return try await withCheckedThrowingContinuation { continuation in
            let request = PictureRequest(continuation)
            requests[id] = request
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

/// Knows how the user holds the device, also if the screen does not turn.
///
/// The coordinator lives on a queue of its own. On an iPhone with iOS 27, creating it on the queue of the session has stopped
/// that queue for good, and with it the camera.
private final class Horizon: Sendable {
    /// Upright until the device has reported something else.
    private let latestAngle = Mutex<CGFloat>(90)
    private let queue = DispatchQueue(label: "camera.horizon")
    /// Only the queue uses it. The observation ends with the coordinator.
    private nonisolated(unsafe) var observed: (AVCaptureDevice.RotationCoordinator, NSKeyValueObservation)?

    init(of device: AVCaptureDevice) {
        // The coordinator only reads from it.
        nonisolated(unsafe) let device = device
        queue.async { [self] in
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
            let observation = coordinator.observe(
                \.videoRotationAngleForHorizonLevelCapture,
                options: [.initial, .new]
            ) { [weak self] coordinator, _ in
                let angle = coordinator.videoRotationAngleForHorizonLevelCapture
                self?.latestAngle.withLock { $0 = angle }
            }
            observed = (coordinator, observation)
        }
    }

    /// Does not wait for the device.
    var angle: CGFloat { latestAngle.withLock(\.self) }
}

/// All lenses of the camera together, which work like a single one.
///
/// `@unchecked`: Only the queue of the camera changes the device.
final class Lens: @unchecked Sendable {
    private let device: AVCaptureDevice
    private let latestFieldOfView: Mutex<Double>
    private var observation: NSKeyValueObservation?

    fileprivate init(_ device: AVCaptureDevice) {
        self.device = device
        latestFieldOfView = Mutex(device.halfFieldOfView)
        // The Camera Control zooms, too.
        observation = device.observe(\.videoZoomFactor) { [weak self] device, _ in
            let fieldOfView = device.halfFieldOfView
            self?.latestFieldOfView.withLock { $0 = fieldOfView }
        }
    }

    /// Half of the angle along the longer edge of the picture, in degrees.
    ///
    /// Every frame asks for it, so it does not wait for the device, which is busy while the session starts.
    var halfFieldOfView: Double { latestFieldOfView.withLock(\.self) }

    fileprivate func zoom(by factor: Double) throws {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        let available = device.minAvailableVideoZoomFactor...device.maxAvailableVideoZoomFactor
        // Beyond this one, there are only pixels to see.
        let range = device.activeFormat.systemRecommendedVideoZoomRange?.clamped(to: available) ?? available
        device.videoZoomFactor = min(max(device.videoZoomFactor * factor, range.lowerBound), range.upperBound)
    }
}

extension AVCaptureDevice {
    fileprivate var halfFieldOfView: Double {
        let fieldOfView =
            isGeometricDistortionCorrectionEnabled
            ? activeFormat.geometricDistortionCorrectedVideoFieldOfView : activeFormat.videoFieldOfView
        return atan(tan(Double(fieldOfView) / 2 * .pi / 180) / videoZoomFactor) * 180 / .pi
    }

    /// Begins with the wide-angle lens, and does not focus on a branch or a window.
    fileprivate func prepareForSky() throws {
        try lockForConfiguration()
        defer { unlockForConfiguration() }
        if constituentDevices.first?.deviceType == .builtInUltraWideCamera,
            let factor = virtualDeviceSwitchOverVideoZoomFactors.first
        {
            videoZoomFactor = factor.doubleValue
        }
        if isAutoFocusRangeRestrictionSupported { autoFocusRangeRestriction = .far }
    }
}
