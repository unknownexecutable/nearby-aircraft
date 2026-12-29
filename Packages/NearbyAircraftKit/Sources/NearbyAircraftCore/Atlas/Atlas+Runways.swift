import Foundation

extension Atlas {
    /// Returns both directions of all runways in an area.
    package func runways(around center: Coordinate, radius: NauticalMiles) -> RunwaySet {
        RunwaySet(runwayRecords(in: BoundingBox(around: center, radius: radius)), around: center)
    }

    /// Whether an aircraft is over a runway or next to it, and at most as high above it as given.
    func hasRunway(at position: Coordinate, within height: Feet, below altitude: Feet) -> Bool {
        // In Amsterdam, a runway ends 3.8 miles from the location of the airport.
        let surroundings = runways(around: position, radius: 4)
        let aircraft = surroundings.projection.point(of: position)
        return surroundings.runways.contains { runway in
            altitude - runway.elevation < height && runway.closestPoint(to: aircraft).distance(to: aircraft) < 0.3
        }
    }

    /// Returns the runways of the airports in an area. The most important airports are first.
    fileprivate func runwayRecords(in area: BoundingBox) -> [RunwayRecord] {
        query(
            """
            SELECT
                airport.id, CASE iata WHEN '' THEN icao ELSE iata END, country, latitude, longitude, has_scheduled_service,
                designator1, latitude1, longitude1, elevation1, displacement1,
                designator2, latitude2, longitude2, elevation2, displacement2, length
            FROM airport JOIN runway ON runway.airport = airport.id
            WHERE \(BoundingBox.containsLocation) AND kind <= \(Airport.Kind.seaplaneBase.rawValue)
                AND latitude1 IS NOT NULL
            ORDER BY airport.id
            """,
            area.parameters
        ) { RunwayRecord($0) }
    }
}

/// The runways around the aircraft on a map.
///
/// The map is divided into cells of half a degree. All aircraft in a cell share the same runways and projection.
struct RunwayCells: Sendable {
    private var cells: [SIMD2<Int>: RunwaySet]

    /// Leaves at least 25 miles from any point in a cell.
    private static let radius: NauticalMiles = 46

    /// Loads the runways around all positions.
    ///
    /// - Parameters:
    ///   - bounds: Contains all positions.
    ///   - previous: Its runways are used again.
    init(around positions: [Coordinate], in bounds: BoundingBox, previous: RunwayCells? = nil) {
        let needed = Set(positions.map(Self.cell))
        cells = previous?.cells.filter { needed.contains($0.key) } ?? [:]
        let missing = needed.subtracting(cells.keys)
        guard !missing.isEmpty else { return }
        // One query for all cells is much faster than one for each.
        let records = Atlas.bundled.runwayRecords(in: bounds.expanded(by: 2 * Self.radius))
        for cell in missing {
            let center = Coordinate(
                clampingLatitude: (Double(cell.x) + 0.5) / 2,
                longitude: (Double(cell.y) + 0.5) / 2
            )
            let area = BoundingBox(around: center, radius: Self.radius)
            cells[cell] = RunwaySet(records.filter { area.contains($0.airportLocation) }, around: center)
        }
    }

    private static func cell(of position: Coordinate) -> SIMD2<Int> {
        SIMD2(Int((position.latitude * 2).rounded(.down)), Int((position.longitude * 2).rounded(.down)))
    }

    /// The runways that an aircraft could land on, or `nil` if they were not loaded.
    subscript(position: Coordinate) -> RunwaySet? { cells[Self.cell(of: position)] }
}

private struct RunwayRecord: Sendable {
    let airport: Int
    let code: String
    let country: String
    let airportLocation: Coordinate
    let hasScheduledService: Bool
    let first: RunwayEnd
    let second: RunwayEnd
    let length: NauticalMiles

    init(_ row: SQLiteConnection.Row) {
        airport = row.integer(0)
        code = row.text(1)
        country = row.text(2)
        airportLocation = Coordinate(clampingLatitude: row.real(3), longitude: row.real(4))
        hasScheduledService = row.integer(5) != 0
        first = RunwayEnd(row, 6)
        second = RunwayEnd(row, 11)
        length = row.real(16) / feetPerNauticalMile
    }

    /// Returns both directions.
    func runways(rank: Int, on projection: LocalProjection) -> [Runway] {
        [(first, second), (second, first)].map { start, end in
            let (a, b) = (projection.point(of: start.coordinate), projection.point(of: end.coordinate))
            let heading = atan2(b.x - a.x, b.y - a.y)
            // In the United States, a leading zero is left out: `4L` instead of `04L`.
            let number = country == "US" ? start.designator.trimmingPrefix("0") : start.designator[...]
            return Runway(
                threshold: LocalPoint(
                    x: a.x + sin(heading) * start.displacement,
                    y: a.y + cos(heading) * start.displacement
                ),
                heading: compassDegrees(heading / radiansPerDegree),
                // Some coordinates are old, and a distance to the east depends on the center of the projection.
                length: max(length, a.distance(to: b)),
                displacement: start.displacement,
                elevation: start.elevation,
                airportRank: rank,
                hasScheduledService: hasScheduledService,
                name: "\(code) \(number)".trimmingCharacters(in: .whitespaces)
            )
        }
    }
}

private struct RunwayEnd: Sendable {
    let designator: String
    let coordinate: Coordinate
    let elevation: Feet
    let displacement: NauticalMiles

    /// - Parameter column: The first of five columns.
    init(_ row: SQLiteConnection.Row, _ column: Int32) {
        designator = row.text(column)
        coordinate = Coordinate(clampingLatitude: row.real(column + 1), longitude: row.real(column + 2))
        elevation = row.real(column + 3)
        displacement = row.real(column + 4) / feetPerNauticalMile
    }
}

extension RunwaySet {
    /// - Parameter records: In the order of the importance of their airports.
    fileprivate init(_ records: [RunwayRecord], around center: Coordinate) {
        let projection = LocalProjection(center: center)
        var runways: [Runway] = []
        var rank = -1
        var lastAirport: Int?
        for record in records {
            // The model distinguishes only the most important airports of an area.
            if record.airport != lastAirport { rank = min(rank + 1, 8) }
            lastAirport = record.airport
            runways += record.runways(rank: rank, on: projection)
        }
        self.init(projection: projection, runways: runways)
    }
}
