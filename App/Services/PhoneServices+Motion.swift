import CoreLocation
import CoreMotion
import NearbyAircraftCore
import NearbyAircraftPresentation
import UIKit

extension PhoneServices {
    /// iOS calculates true north from the location. If the user does not allow that, it only knows where the compass points.
    private var referenceFrame: CMAttitudeReferenceFrame {
        UserLocation.isDenied ? .xMagneticNorthZVertical : .xTrueNorthZVertical
    }

    var attitude: DeviceAttitude? {
        guard let motion = motionManager.deviceMotion else { return nil }
        let matrix = motion.attitude.rotationMatrix
        return DeviceAttitude(
            matrix: (
                SIMD3(matrix.m11, matrix.m12, matrix.m13), SIMD3(matrix.m21, matrix.m22, matrix.m23),
                SIMD3(matrix.m31, matrix.m32, matrix.m33)
            ),
            orientation: screenOrientation,
            isCompassAccurate: [.medium, .high].contains(motion.magneticField.accuracy),
            isMagnetic: motionManager.attitudeReferenceFrame == .xMagneticNorthZVertical
        )
    }

    /// How far the device leans to the right and forward, compared with how one usually holds it. Each number is from -1 to 1.
    var lean: SIMD2<Double> {
        guard let gravity = motionManager.deviceMotion?.gravity else { return .zero }
        return SIMD2(1.5 * gravity.x, 1.2 * (gravity.z + 0.65)).clamped(
            lowerBound: SIMD2(-1, -1),
            upperBound: SIMD2(1, 1)
        )
    }

    private var screenOrientation: DeviceAttitude.ScreenOrientation {
        let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        return switch scene?.effectiveGeometry.interfaceOrientation {
        case .landscapeLeft: .landscapeLeft
        case .landscapeRight: .landscapeRight
        default: .portrait
        }
    }

    func startMotionUpdates(for use: MotionUse) {
        motionUses.append(use)
        updateMotion()
    }

    func stopMotionUpdates(for use: MotionUse) {
        if let index = motionUses.firstIndex(of: use) { motionUses.remove(at: index) }
        updateMotion()
    }

    private func updateMotion() {
        guard !motionUses.isEmpty else { return motionManager.stopDeviceMotionUpdates() }
        guard CMMotionManager.availableAttitudeReferenceFrames().contains(referenceFrame) else { return }
        motionManager.deviceMotionUpdateInterval =
            motionUses.contains(.sight) ? 1 / 100 : motionUses.contains(.card) ? 1 / 30 : 1 / 2
        guard !motionManager.isDeviceMotionActive else { return }
        // If the compass has to be calibrated, iOS explains how.
        motionManager.showsDeviceMovementDisplay = motionUses.contains { $0 != .card }
        motionManager.startDeviceMotionUpdates(using: referenceFrame)
    }
}
