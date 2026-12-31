import Foundation
import NearbyAircraftCore

/// Where places appear on the screen of a scope. North is up.
struct ScopeViewport: Sendable, Equatable {
    let bounds: CGRect
    /// The position of the antenna.
    let center: CGPoint
    /// From the antenna to the edge that is the farthest away. The corners show a little more.
    let range: NauticalMiles

    private var maximumDistances: (x: Double, y: Double) {
        (max(center.x - bounds.minX, bounds.maxX - center.x), max(center.y - bounds.minY, bounds.maxY - center.y))
    }

    var pointsPerMile: Double { max(1, maximumDistances.x, maximumDistances.y) / max(1, range) }

    /// From the antenna to the farthest corner, in points.
    var radius: Double { hypot(maximumDistances.x, maximumDistances.y) }

    func point(of position: LocalPoint) -> CGPoint {
        CGPoint(x: center.x + position.x * pointsPerMile, y: center.y - position.y * pointsPerMile)
    }

    /// Returns a point in a direction from the antenna.
    ///
    /// - Parameter direction: Clockwise from north.
    func point(toward direction: Degrees, distance: Double) -> CGPoint {
        let angle = direction * radiansPerDegree
        return CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
    }

    func contains(_ point: CGPoint, margin: Double = 0) -> Bool {
        bounds.insetBy(dx: -margin, dy: -margin).contains(point)
    }

    /// Returns how far away the edge of the screen is in a direction.
    func distanceToEdge(toward direction: Degrees) -> Double {
        let angle = direction * radiansPerDegree
        let (dx, dy) = (sin(angle), -cos(angle))
        let horizontal = (dx > 0 ? bounds.maxX - center.x : center.x - bounds.minX) / max(1e-9, abs(dx))
        let vertical = (dy > 0 ? bounds.maxY - center.y : center.y - bounds.minY) / max(1e-9, abs(dy))
        return min(horizontal, vertical)
    }
}
