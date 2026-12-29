import Foundation

/// The circles to query so that the map shows all aircraft.
///
/// The servers answer queries for circles of up to 250 miles. A map of a city or a region needs one circle. A map of a
/// country needs many, which are taken from a fixed grid. After a small movement of the map, the areas that remain visible
/// therefore need no new queries.
struct AreaPlan {
    let viewport: MapViewport
    let maximumCount: Int
    /// The most important ones first.
    let areas: [CoverageArea]
    let isSingleArea: Bool

    static let maximumRadius: NauticalMiles = 250
    /// Leaves room to move a map with a single area a little before it needs another one.
    static let maximumSingleAreaDistance: NauticalMiles = 235

    /// - Parameters:
    ///   - maximumCount: If the map needs more areas than this, the ones with the least traffic are left out.
    ///   - previous: Its circle is kept as long as it covers the map.
    init(for viewport: MapViewport, maximumCount: Int, previous: AreaPlan? = nil) {
        self.viewport = viewport
        self.maximumCount = maximumCount
        let center = viewport.center
        let corners = [.zero, CGPoint(x: 0, y: viewport.size.height)]
        let distance = corners.map { center.distance(to: viewport.coordinate(at: $0)) }.max() ?? 0
        isSingleArea = distance <= Self.maximumSingleAreaDistance
        guard !isSingleArea else {
            if let previous, previous.isSingleArea, let circle = previous.areas.first,
                center.distance(to: circle.center) + distance <= circle.radius,
                circle.radius <= max(12, distance * 2.5)
            {
                areas = [circle]
            } else {
                let radius = min(Self.maximumRadius, (distance * 1.25 + 3).rounded(.up))
                areas = [CoverageArea(center: CoarseCoordinate(center).coordinate, radius: radius)]
            }
            return
        }
        // There is traffic where there are airports.
        let airports = Atlas.bundled.airports(in: viewport.boundingBox, atLeast: .medium, limit: 5000)
        let airportCounts = Dictionary(grouping: airports) { AreaGrid.cell(at: $0.coordinate) }.mapValues(\.count)
        let weightedAreas = AreaGrid.cells(intersecting: viewport.boundingBox).map { cell in
            // The user looks at the center of the screen, so areas close to it come first.
            let area = cell.area
            let distance = center.distance(to: area.center)
            let weight = Double(1 + airportCounts[cell, default: 0]) / (1 + distance / Self.maximumRadius)
            return (area: area, weight: weight)
        }
        areas = weightedAreas.sorted { $0.weight > $1.weight }.prefix(maximumCount).map(\.area)
    }
}

/// A grid of circles that covers the whole world.
///
/// The world is divided into rows of 6 degrees of latitude, and every row into as many cells as necessary for a circle with
/// the maximum radius to contain each of them.
enum AreaGrid {
    struct Cell: Hashable {
        fileprivate let row: Int
        /// Starting at the antimeridian.
        fileprivate let column: Int

        /// The circle around the cell.
        var area: CoverageArea {
            let longitude = -180 + (Double(column) + 0.5) * columnWidth(ofRow: row)
            let center = Coordinate(clampingLatitude: centerLatitude(ofRow: row), longitude: longitude)
            return CoverageArea(center: center, radius: AreaPlan.maximumRadius)
        }
    }

    static let rowCount = 30
    private static let rowHeight: Degrees = 6
    /// Circles are planned a little smaller than they are, to be safe from rounding errors.
    private static let safetyMargin: NauticalMiles = 1

    private static func centerLatitude(ofRow row: Int) -> Degrees { -90 + (Double(row) + 0.5) * rowHeight }

    /// The spherical law of cosines yields the longitude at which a circle around the center of a cell crosses the edge of
    /// the row. The edge closer to the equator is the longer one, so it determines the width of the cells.
    static func columnCount(ofRow row: Int) -> Int {
        let latitude = centerLatitude(ofRow: row)
        let center = latitude * radiansPerDegree
        let longerEdge = (abs(latitude) - rowHeight / 2) * (latitude < 0 ? -1 : 1) * radiansPerDegree
        let radius = (AreaPlan.maximumRadius - safetyMargin) / 60 * radiansPerDegree
        let cosine = (cos(radius) - sin(center) * sin(longerEdge)) / (cos(center) * cos(longerEdge))
        // Close to a pole, a single circle contains the whole row.
        guard cosine > -1 else { return 1 }
        let halfWidth = acos(min(1, cosine)) / radiansPerDegree
        return max(1, Int((180 / halfWidth).rounded(.up)))
    }

    private static func columnWidth(ofRow row: Int) -> Degrees { 360 / Double(columnCount(ofRow: row)) }

    private static func row(at latitude: Degrees) -> Int { min(rowCount - 1, Int((latitude + 90) / rowHeight)) }

    static func cell(at coordinate: Coordinate) -> Cell {
        let row = row(at: coordinate.latitude)
        let column = Int((coordinate.longitude + 180) / columnWidth(ofRow: row))
        return Cell(row: row, column: column % columnCount(ofRow: row))
    }

    static func cells(intersecting box: BoundingBox) -> [Cell] {
        (row(at: box.south)...row(at: box.north)).flatMap { row in
            let columnCount = columnCount(ofRow: row)
            let first = Int((box.west + 180) / columnWidth(ofRow: row))
            let last = Int((box.west + 180 + box.width) / columnWidth(ofRow: row))
            return (first...min(last, first + columnCount - 1)).map { Cell(row: row, column: $0 % columnCount) }
        }
    }
}
