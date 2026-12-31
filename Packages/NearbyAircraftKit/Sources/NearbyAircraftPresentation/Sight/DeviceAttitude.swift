import Foundation
import NearbyAircraftCore

/// How the user holds the device: the directions of its screen in the world. All vectors point east, north and up.
public struct DeviceAttitude: Sendable, Equatable {
    public enum ScreenOrientation: Sendable {
        case portrait
        /// The top of the device is on the left.
        case landscapeRight
        /// The top of the device is on the right.
        case landscapeLeft
    }

    /// Along the lower edge of the screen, to the right.
    private(set) var right: SIMD3<Double>
    private(set) var up: SIMD3<Double>
    /// Out of the back of the device.
    private(set) var forward: SIMD3<Double>
    /// `false` if something magnetic is nearby.
    public let isCompassAccurate: Bool
    /// Whether north is where a compass points. Without the location, a device does not know the other one.
    private(set) var isMagnetic: Bool

    /// - Parameters:
    ///   - matrix: The rows of a rotation matrix of Core Motion.
    ///   - isMagnetic: `true` for the reference frame `xMagneticNorthZVertical`, and `false` for `xTrueNorthZVertical`.
    public init(
        matrix: (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>),
        orientation: ScreenOrientation,
        isCompassAccurate: Bool,
        isMagnetic: Bool
    ) {
        // The axes of the reference frame point north, west and up.
        func world(_ row: SIMD3<Double>) -> SIMD3<Double> { SIMD3(-row.y, row.x, row.z) }
        let (x, y) = (world(matrix.0), world(matrix.1))
        (right, up) =
            switch orientation {
            case .portrait: (x, y)
            case .landscapeRight: (-y, x)
            case .landscapeLeft: (y, -x)
            }
        // The third axis comes out of the screen.
        forward = -world(matrix.2)
        self.isCompassAccurate = isCompassAccurate
        self.isMagnetic = isMagnetic
    }

    /// The attitude of a device through which the user looks in a direction.
    package init(
        azimuth: Degrees,
        elevation: Degrees,
        orientation: ScreenOrientation = .portrait,
        isCompassAccurate: Bool = true,
        isMagnetic: Bool = false
    ) {
        let forward = SIMD3(azimuth: azimuth, elevation: elevation)
        let right = SIMD3(azimuth: azimuth + 90, elevation: 0)
        let up = right.cross(forward)
        let (x, y) =
            switch orientation {
            case .portrait: (right, up)
            case .landscapeRight: (up, -right)
            case .landscapeLeft: (-up, right)
            }
        func row(_ vector: SIMD3<Double>) -> SIMD3<Double> { SIMD3(vector.y, -vector.x, vector.z) }
        self.init(
            matrix: (row(x), row(y), row(-forward)),
            orientation: orientation,
            isCompassAccurate: isCompassAccurate,
            isMagnetic: isMagnetic
        )
    }

    /// Where the user looks, clockwise from north. If the device lies flat in the hand, its upper edge points there.
    var facing: Degrees {
        let direction = forward.z < -0.7 ? up : forward
        return compassDegrees(atan2(direction.x, direction.y) / radiansPerDegree)
    }

    /// - Parameter variation: How far magnetic north lies east of true north.
    func relativeToTrueNorth(_ variation: Degrees) -> DeviceAttitude {
        guard isMagnetic else { return self }
        var attitude = turned(by: variation)
        attitude.isMagnetic = false
        return attitude
    }

    /// Returns the attitude as if the device had been turned to the right.
    func turned(by angle: Degrees) -> DeviceAttitude {
        let (sine, cosine) = (sin(angle * radiansPerDegree), cos(angle * radiansPerDegree))
        func turned(_ vector: SIMD3<Double>) -> SIMD3<Double> {
            SIMD3(vector.x * cosine + vector.y * sine, vector.y * cosine - vector.x * sine, vector.z)
        }
        var attitude = self
        (attitude.right, attitude.up, attitude.forward) = (turned(right), turned(up), turned(forward))
        return attitude
    }
}

extension SIMD3<Double> {
    /// The unit vector that points to a place in the sky.
    package init(azimuth: Degrees, elevation: Degrees) {
        let (azimuth, elevation) = (azimuth * radiansPerDegree, elevation * radiansPerDegree)
        self.init(sin(azimuth) * cos(elevation), cos(azimuth) * cos(elevation), sin(elevation))
    }

    func cross(_ other: Self) -> Self {
        Self(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x)
    }
}
