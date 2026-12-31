import Foundation

#if canImport(CoreGraphics)
// On Apple's systems, it lets points and sizes be compared. One import is enough for the whole module.
import CoreGraphics
#endif

/// The part of the world that a map on the screen shows, in the Mercator projection.
///
/// The map always fills the screen, which limits how far it can be moved and zoomed out.
public struct MapViewport: Sendable, Equatable {
    public let center: Coordinate
    /// Points per degree of longitude.
    package let pointsPerDegree: Double
    public let size: CGSize

    /// From the whole world on 360 points to a mile on 500 points.
    static let scaleRange = 1.0...30_000.0
    /// Where the map ends in the north and in the south.
    static let maximumLatitude: Degrees = 85

    private static let maxY = MercatorProjection.y(ofLatitude: maximumLatitude)

    package init(center: Coordinate, pointsPerDegree: Double, size: CGSize) {
        // SwiftUI proposes a size of zero before the first layout.
        self.size = CGSize(width: max(1, size.width), height: max(1, size.height))
        self.pointsPerDegree = Self.clampedScale(pointsPerDegree, for: self.size)
        // Half of the screen has to fit between the center and the edge of the map.
        let limit = max(0, Self.maxY - self.size.height / 2 / self.pointsPerDegree)
        let y = MercatorProjection.y(ofLatitude: center.latitude)
        self.center =
            abs(y) <= limit
            ? center
            : Coordinate(
                clampingLatitude: MercatorProjection.latitude(ofY: y.clamped(to: -limit...limit)),
                longitude: center.longitude
            )
    }

    /// Creates a viewport that shows a circle around a location as large as possible.
    public init(around center: Coordinate, radius: NauticalMiles, size: CGSize) {
        let milesPerPoint = 2 * radius / min(size.width, size.height)
        self.init(
            center: center,
            pointsPerDegree: 60 * cos(center.latitude * radiansPerDegree) / milesPerPoint,
            size: size
        )
    }

    private static func clampedScale(_ scale: Double, for size: CGSize) -> Double {
        scale.clamped(
            to: max(scaleRange.lowerBound, size.width / 360, size.height / (2 * maxY))...scaleRange.upperBound
        )
    }

    // MARK: Visible area

    /// The scale at the center.
    public var milesPerPoint: Double { 60 * cos(center.latitude * radiansPerDegree) / pointsPerDegree }

    public var projection: MercatorProjection { MercatorProjection(center: center) }

    var boundingBox: BoundingBox { boundingBox(expandedBy: 0) }

    /// The visible area, extended on each side by a fraction of its size.
    func boundingBox(expandedBy fraction: Double) -> BoundingBox {
        let width = min(360, size.width * (1 + 2 * fraction) / pointsPerDegree)
        let halfHeight = size.height * (0.5 + fraction) / pointsPerDegree
        let y = MercatorProjection.y(ofLatitude: center.latitude)
        return BoundingBox(
            south: MercatorProjection.latitude(ofY: y - halfHeight),
            north: MercatorProjection.latitude(ofY: y + halfHeight),
            west: center.longitude - width / 2,
            width: width
        )
    }

    // MARK: Screen coordinates

    public func point(of coordinate: Coordinate) -> CGPoint {
        let east = signedDegrees(coordinate.longitude - center.longitude)
        let north =
            MercatorProjection.y(ofLatitude: coordinate.latitude) - MercatorProjection.y(ofLatitude: center.latitude)
        return CGPoint(x: size.width / 2 + east * pointsPerDegree, y: size.height / 2 - north * pointsPerDegree)
    }

    public func coordinate(at point: CGPoint) -> Coordinate {
        let y = MercatorProjection.y(ofLatitude: center.latitude) + (size.height / 2 - point.y) / pointsPerDegree
        return Coordinate(
            clampingLatitude: MercatorProjection.latitude(ofY: y),
            longitude: center.longitude + (point.x - size.width / 2) / pointsPerDegree
        )
    }

    /// Where a picture belongs on the screen that was drawn for another viewport. Moving and scaling it is much cheaper than
    /// drawing a new one for every step of a gesture.
    public struct Placement: Sendable, Equatable {
        /// Points per nautical mile.
        public let scale: Double
        public let origin: CGPoint

        public func point(_ point: LocalPoint) -> CGPoint {
            CGPoint(x: origin.x + point.x * scale, y: origin.y - point.y * scale)
        }
    }

    public func placement(of projection: MercatorProjection) -> Placement {
        Placement(scale: pointsPerDegree / projection.milesPerDegree, origin: point(of: projection.center))
    }

    /// On a small scale, the world repeats on the left and on the right. Returns a placement for each copy that is visible.
    public func placements(of projection: MercatorProjection) -> [Placement] {
        let placement = placement(of: projection)
        let worldWidth = 360 * pointsPerDegree
        return [-worldWidth, 0, worldWidth].map { offset in
            Placement(scale: placement.scale, origin: CGPoint(x: placement.origin.x + offset, y: placement.origin.y))
        }.filter { abs($0.origin.x - size.width / 2) < (worldWidth + size.width) / 2 }
    }

    // MARK: Changes

    /// The location under the finger stays under it.
    package func panned(by translation: CGSize) -> MapViewport {
        let center = CGPoint(x: size.width / 2 - translation.width, y: size.height / 2 - translation.height)
        return MapViewport(center: coordinate(at: center), pointsPerDegree: pointsPerDegree, size: size)
    }

    /// The location at the anchor stays there.
    package func zoomed(by factor: Double, at anchor: CGPoint) -> MapViewport {
        let scale = Self.clampedScale(pointsPerDegree * factor, for: size)
        // Zooming in moves the center towards the anchor, zooming out moves it away.
        let ratio = pointsPerDegree / scale
        let center = CGPoint(
            x: anchor.x + (size.width / 2 - anchor.x) * ratio,
            y: anchor.y + (size.height / 2 - anchor.y) * ratio
        )
        return MapViewport(center: coordinate(at: center), pointsPerDegree: scale, size: size)
    }

    package func resized(to size: CGSize) -> MapViewport {
        MapViewport(center: center, pointsPerDegree: pointsPerDegree, size: size)
    }

    package func centered(at center: Coordinate) -> MapViewport {
        MapViewport(center: center, pointsPerDegree: pointsPerDegree, size: size)
    }
}
