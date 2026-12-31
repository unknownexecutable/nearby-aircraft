@preconcurrency import AVFoundation
import SwiftUI
import UIKit

/// What the camera sees. It fills the view.
struct CameraPreview: UIViewRepresentable {
    let camera: Camera

    func makeUIView(context: Context) -> CameraPreviewView { CameraPreviewView(camera) }
    func updateUIView(_ view: CameraPreviewView, context: Context) {}
    static func dismantleUIView(_ view: CameraPreviewView, coordinator: ()) { view.disconnect() }
}

final class CameraPreviewView: UIView {
    private let camera: Camera
    private let preview: AVCaptureVideoPreviewLayer
    private var rotation: NSKeyValueObservation?

    init(_ camera: Camera) {
        self.camera = camera
        preview = AVCaptureVideoPreviewLayer(session: camera.session)
        super.init(frame: .zero)
        preview.videoGravity = .resizeAspectFill
        layer.addSublayer(preview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("The view is not in a storyboard.") }

    /// The page has closed. From here on, only the camera uses the layer.
    func disconnect() {
        preview.removeFromSuperlayer()
        nonisolated(unsafe) let preview = preview
        Task { [camera] in await camera.disconnect(preview) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // If the user turns the device upside down, the size stays the same, and nothing else would call for a new layout.
        rotation = window?.windowScene?.observe(\.effectiveGeometry) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.setNeedsLayout() }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        preview.frame = bounds
        // The picture has to turn with the screen, because the drawing on top of it does, too.
        let angle: CGFloat =
            switch window?.windowScene?.effectiveGeometry.interfaceOrientation {
            case .landscapeRight: 0
            case .landscapeLeft: 180
            default: 90
            }
        if preview.connection?.isVideoRotationAngleSupported(angle) == true {
            preview.connection?.videoRotationAngle = angle
        }
    }
}
