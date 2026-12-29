import Foundation

/// What lies beneath the aircraft on the map: coasts, lakes, borders, runways, airports and cities, ready to be drawn.
///
/// It extends beyond the visible area, so that the user can move the map while a new one is created.
public struct MapBackground: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public enum Kind: Int, Sendable {
            // The numbers are those in the atlas.
            case coast
            case lakeShore
            case countryBorder
            /// Between states or provinces.
            case stateBorder
            case runway
        }

        public let kind: Kind
        /// Whether this is a border that not all countries recognize.
        public let isDisputed: Bool
        /// In the ``projection``.
        public let points: [LocalPoint]
    }

    /// How closely the lines follow the originals.
    enum Detail: Int {
        case world
        case continent
        case region

        /// The lines deviate from the originals by at most about one point on the screen.
        init(milesPerPoint: Double) {
            switch milesPerPoint {
            case ...0.7: self = .region
            case ...6: self = .continent
            default: self = .world
            }
        }

        /// The number of decimals of the encoded points.
        fileprivate var decimals: Int { self == .world ? 2 : 3 }
    }

    public let projection: MercatorProjection
    public let lines: [Line]
    /// The most important ones first.
    public let airports: [Atlas.Airport]
    /// The most important ones first.
    package let cities: [Atlas.City]

    private let bounds: BoundingBox
    private let milesPerPoint: Double

    /// On a larger map, a runway would only be a dot.
    private static let maximumMilesPerPointWithRunways = 0.3

    public init(for viewport: MapViewport, atlas: Atlas = .bundled) {
        projection = viewport.projection
        milesPerPoint = viewport.milesPerPoint
        bounds = viewport.boundingBox(expandedBy: 0.5)
        let hasRunways = milesPerPoint < Self.maximumMilesPerPointWithRunways
        lines =
            atlas.mapLines(Detail(milesPerPoint: milesPerPoint), in: bounds, projection)
            + (hasRunways ? atlas.runwayLines(in: bounds, projection) : [])
        let kind: Atlas.Airport.Kind =
            switch milesPerPoint {
            case ...0.6: .seaplaneBase
            case ...3: .medium
            default: .large
            }
        airports = atlas.airports(in: bounds, atLeast: kind, limit: 80)
        cities = atlas.cities(in: bounds, limit: 60)
    }

    /// The whole world with few details. It fills the map until there is a background of a new area.
    public static let world = MapBackground(
        for: MapViewport(
            center: Coordinate(clampingLatitude: 0, longitude: 0),
            pointsPerDegree: 1,
            size: CGSize(width: 360, height: 360)
        )
    )

    /// Whether the background extends to the edges of the map.
    public func contains(_ viewport: MapViewport) -> Bool { bounds.contains(viewport.boundingBox) }

    /// Whether the background is still good enough after the map has been moved.
    package func covers(_ viewport: MapViewport) -> Bool {
        (0.5...1.8).contains(viewport.milesPerPoint / milesPerPoint)
            && Detail(milesPerPoint: viewport.milesPerPoint) == Detail(milesPerPoint: milesPerPoint)
            && contains(viewport)
    }
}

extension Atlas {
    fileprivate func mapLines(
        _ detail: MapBackground.Detail,
        in bounds: BoundingBox,
        _ projection: MercatorProjection
    ) -> [MapBackground.Line] {
        query(
            "SELECT layer, is_disputed, points FROM map_line WHERE detail = ? AND \(BoundingBox.intersectsBox)",
            [.integer(detail.rawValue)] + bounds.parameters
        ) { row in
            let kind = MapBackground.Line.Kind(rawValue: row.integer(0)) ?? .coast
            let isDisputed = row.integer(1) != 0
            return EncodedPolyline.decode(row.text(2), decimals: detail.decimals).projected(projection).map {
                MapBackground.Line(kind: kind, isDisputed: isDisputed, points: $0)
            }
        }.flatMap(\.self)
    }

    fileprivate func runwayLines(in bounds: BoundingBox, _ projection: MercatorProjection) -> [MapBackground.Line] {
        query(
            """
            SELECT latitude1, longitude1, latitude2, longitude2 FROM airport JOIN runway ON runway.airport = airport.id
            WHERE \(BoundingBox.containsLocation) AND kind <= \(Airport.Kind.small.rawValue) AND latitude1 IS NOT NULL
            """,
            bounds.parameters
        ) { row in
            let ends = [0, 2].map { Coordinate(clampingLatitude: row.real($0), longitude: row.real($0 + 1)) }
            return ends.projected(projection).map {
                MapBackground.Line(kind: .runway, isDisputed: false, points: $0)
            }
        }.flatMap(\.self)
    }
}

extension [Coordinate] {
    /// Projects a line. One that leaves the map on one side and continues on the other side becomes two.
    fileprivate func projected(_ projection: MercatorProjection) -> [[LocalPoint]] {
        var lines: [[LocalPoint]] = []
        var line: [LocalPoint] = []
        var lastEast: Degrees?
        for coordinate in self {
            let east = signedDegrees(coordinate.longitude - projection.center.longitude)
            if let lastEast, abs(east - lastEast) > 180 {
                lines.append(line)
                line = []
            }
            lastEast = east
            line.append(projection.point(east: east, latitude: coordinate.latitude))
        }
        return (lines + [line]).filter { $0.count > 1 }
    }
}
