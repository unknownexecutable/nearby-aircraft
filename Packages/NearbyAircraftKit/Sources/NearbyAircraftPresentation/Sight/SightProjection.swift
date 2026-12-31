import Foundation
import NearbyAircraftCore

/// Maps directions to points on the screen, as if the user looked through the device.
struct SightProjection {
    let size: CGSize
    private let attitude: DeviceAttitude
    /// The size of something on the screen, divided by the tangent of the angle that it covers.
    let focalLength: Double

    /// The one of a wide-angle lens, while there is no camera.
    static let standardFieldOfView: Degrees = 32

    /// - Parameter fieldOfView: Half of the angle along the longer edge of the screen. It is that of the camera, because the
    ///   screen of an iPhone is longer than a picture, which fills it from one end to the other.
    init(_ attitude: DeviceAttitude, size: CGSize, fieldOfView: Degrees) {
        self.attitude = attitude
        self.size = size
        focalLength = max(size.width, size.height) / 2 / tan(fieldOfView * radiansPerDegree)
    }

    var center: CGPoint { CGPoint(x: size.width / 2, y: size.height / 2) }
    var bounds: CGRect { CGRect(origin: .zero, size: size) }

    /// `nil` if the user looks straight up or down.
    var azimuthOfCenter: Degrees? {
        let forward = attitude.forward
        return hypot(forward.x, forward.y) > 0.15 ? atan2(forward.x, forward.y) / radiansPerDegree : nil
    }

    var isBelowHorizon: Bool { attitude.forward.z < 0 }

    /// Returns `nil` for what is behind the user or at the edge of what they can see.
    func point(toward direction: SIMD3<Double>) -> CGPoint? {
        let depth = direction.dot(attitude.forward)
        guard depth > 0.2 else { return nil }
        return CGPoint(
            x: center.x + focalLength * direction.dot(attitude.right) / depth,
            y: center.y - focalLength * direction.dot(attitude.up) / depth
        )
    }

    /// Returns how far the user has to turn, and in which direction on the screen.
    func turn(toward direction: SIMD3<Double>) -> (angle: Degrees, direction: SIMD2<Double>) {
        let (x, y) = (direction.dot(attitude.right), -direction.dot(attitude.up))
        let length = hypot(x, y)
        let angle = atan2(length, direction.dot(attitude.forward)) / radiansPerDegree
        // If it is exactly behind the user, any direction is right.
        return (angle, length > 1e-9 ? SIMD2(x, y) / length : SIMD2(1, 0))
    }

    /// Returns the visible parts of a line in the sky.
    func line(through directions: some Sequence<SIMD3<Double>>) -> [LineDrawing.Element] {
        var elements: [LineDrawing.Element] = []
        var last: CGPoint?
        for direction in directions {
            let point = point(toward: direction)
            if let last, let point, bounds.intersects(CGRect(from: last, to: point)) {
                if elements.last?.end != last { elements.append(.move(last)) }
                elements.append(.line(point))
            }
            last = point
        }
        return elements
    }
}

extension CGRect {
    /// The smallest rectangle around two points, but never an empty one.
    fileprivate init(from start: CGPoint, to end: CGPoint) {
        self.init(
            x: min(start.x, end.x) - 0.5,
            y: min(start.y, end.y) - 0.5,
            width: abs(end.x - start.x) + 1,
            height: abs(end.y - start.y) + 1
        )
    }
}
