import ExtensionKit
import LockedCameraCapture
import SwiftUI

/// The camera of the app while the device is locked. There is neither a network nor the data of the app, so the user only takes
/// pictures, and the app finds out which aircraft are on them.
@main
struct CaptureExtension: LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in CaptureScreen(session: session) }
    }
}
