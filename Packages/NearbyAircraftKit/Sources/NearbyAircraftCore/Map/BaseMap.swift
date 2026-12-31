import Foundation

/// The shores, roads, lakes and towns around a location, from OpenStreetMap data. They are more detailed than the atlas.
public struct BaseMap: Sendable, Equatable {
    /// The parts are loaded separately.
    enum Part: CaseIterable {
        case shoresAndTowns
        case roads
        case lakes
    }

    public typealias Line = [Coordinate]

    package struct Town: Sendable, Hashable {
        package let name: String
        package let coordinate: Coordinate
    }

    /// Rounded to a tenth of a degree.
    public let center: Coordinate
    /// In nautical miles.
    public let radius: Int

    /// `nil` until they have been loaded.
    public internal(set) var shores: [Line]?
    public internal(set) var roads: [Line]?
    public internal(set) var lakes: [Line]?
    /// The largest ones first.
    package internal(set) var towns: [Town] = []
    /// The outlines of the land and of the lakes in it, which end at the edge of the map.
    package internal(set) var land: [Line] = []
    package internal(set) var water: [Line] = []

    var missingParts: [Part] {
        [shores == nil ? .shoresAndTowns : nil, roads == nil ? .roads : nil, lakes == nil ? .lakes : nil]
            .compactMap(\.self)
    }

    init(center: Coordinate, radius: Int) {
        self.center = center
        self.radius = radius
    }

    func isSameArea(as other: BaseMap) -> Bool { center == other.center && radius == other.radius }

    /// The area of the map, a little larger than necessary.
    var bounds: BoundingBox {
        let halfHeight = (0.86 * Double(radius) + 3.6) / 60
        let halfWidth = halfHeight / max(0.01, cos(center.latitude * radiansPerDegree))
        return BoundingBox(
            south: center.latitude - halfHeight,
            north: center.latitude + halfHeight,
            west: center.longitude - halfWidth,
            width: 2 * halfWidth
        )
    }

    /// The southwestern and the northeastern corner of the area with these shores and lakes, or `nil` until both have been
    /// loaded.
    public var shoreCorners: (Coordinate, Coordinate)? {
        guard shores != nil, lakes != nil else { return nil }
        let bounds = bounds
        return (
            Coordinate(clampingLatitude: bounds.south, longitude: bounds.west),
            Coordinate(clampingLatitude: bounds.north, longitude: bounds.west + bounds.width)
        )
    }
}
