import Foundation

/// An area between two parallels and two meridians. It can cross the antimeridian.
struct BoundingBox: Sendable, Hashable {
    let south: Degrees
    let north: Degrees
    let west: Degrees
    /// The extent to the east. An eastern edge would need special cases for boxes that cross the antimeridian.
    let width: Degrees

    init(south: Degrees, north: Degrees, west: Degrees, width: Degrees) {
        self.south = max(south, -90)
        self.north = min(north, 90)
        self.west = signedDegrees(west)
        self.width = min(width, 360)
    }

    /// Creates the smallest box that contains a circle. Near a pole it spans all longitudes.
    init(around center: Coordinate, radius: NauticalMiles) {
        let halfHeight = radius / 60
        // Meridians converge towards the poles, so the edge closest to a pole determines the width.
        let polarLatitude = max(abs(center.latitude - halfHeight), abs(center.latitude + halfHeight))
        let width = polarLatitude >= 89.5 ? 360 : min(360, 2 * halfHeight / cos(polarLatitude * radiansPerDegree))
        self.init(
            south: center.latitude - halfHeight,
            north: center.latitude + halfHeight,
            west: center.longitude - width / 2,
            width: width
        )
    }

    func contains(_ coordinate: Coordinate) -> Bool {
        guard coordinate.latitude >= south, coordinate.latitude <= north else { return false }
        return width >= 360 || compassDegrees(coordinate.longitude - west) <= width
    }

    func contains(_ other: BoundingBox) -> Bool {
        guard other.south >= south, other.north <= north else { return false }
        if width >= 360 { return true }
        // Rounding can put an equal western edge slightly further west, which must not count as almost a full circle.
        let tolerance = 1e-9
        let offset = compassDegrees(other.west - west)
        return (offset > 360 - tolerance ? 0 : offset) + other.width <= width + tolerance
    }

    func expanded(by distance: NauticalMiles) -> BoundingBox {
        let height = distance / 60
        let polarLatitude = min(90, max(abs(south - height), abs(north + height)))
        let side = polarLatitude >= 89.5 ? 360 : height / cos(polarLatitude * radiansPerDegree)
        return BoundingBox(south: south - height, north: north + height, west: west - side, width: width + 2 * side)
    }
}
