import NearbyAircraftCapture
import NearbyAircraftCore

@testable import NearbyAircraftPresentation

extension LockedPicture.Details {
    /// - Parameter azimuth: Relative to magnetic north.
    init(azimuth: Degrees, elevation: Degrees, fieldOfView: Degrees) {
        let attitude = DeviceAttitude(azimuth: azimuth, elevation: elevation)
        // The reference frame of Core Motion points north, west and up.
        let rows = [attitude.right, attitude.up, -attitude.forward].map { SIMD3($0.y, -$0.x, $0.z) }
        self.init(attitude: rows, fieldOfView: fieldOfView)
    }
}
