import Foundation

/// Loads base maps from Postpass, a service by Geofabrik that runs SQL queries on OpenStreetMap data.
struct BaseMapSource: Sendable {
    private static let policy = RequestPolicy(server: "postpass.geofabrik.de", minimumInterval: 0, timeout: 15)
    /// More points than this are not visible on a phone.
    private static let maximumPointCount = 4000

    private let gateway: RequestGateway

    init(_ gateway: RequestGateway) { self.gateway = gateway }

    /// Returns a map without contents. The rounded center tells the server only the general area, and the responses can be
    /// used again after the user has moved a little.
    static func emptyMap(for area: CoverageArea) -> BaseMap {
        let center = Coordinate(
            clampingLatitude: (area.center.latitude * 10).rounded() / 10,
            longitude: (area.center.longitude * 10).rounded() / 10
        )
        return BaseMap(center: center, radius: Int(area.radius))
    }

    /// Returns the map with one more part.
    func load(_ part: BaseMap.Part, of map: BaseMap, priority: RequestPriority) async throws -> BaseMap {
        let query = BaseMapQuery(map)
        // Shores and runways hardly ever change.
        return try await gateway.fetch(
            query.url(for: part),
            from: Self.policy,
            priority: priority,
            maximumAge: 30 * 86_400,
            staleIfError: .infinity
        ) { body in
            try Self.adding(part, from: body, to: map)
        }
    }

    static func adding(_ part: BaseMap.Part, from body: Data, to map: BaseMap) throws -> BaseMap {
        struct Response: Decodable {
            struct Row: Decodable {
                let shores, road, lake, town: String?
            }
            let result: [Row]
        }
        guard let row = try JSONDecoder().decode(Response.self, from: body).result.first else {
            throw FeedError.invalidResponse
        }
        let query = BaseMapQuery(map)
        func lines(_ text: String?) -> [BaseMap.Line] {
            EncodedPolyline.decodeAll(text ?? "", decimals: query.decimals)
        }
        var map = map
        switch part {
        case .shoresAndTowns:
            map.land = longest(lines(row.shores))
            map.shores = longest(lines(row.shores).flatMap(query.removingEdges))
            map.towns = (row.town ?? "").split(separator: " ").compactMap(town)
        case .roads: map.roads = longest(lines(row.road))
        case .lakes:
            map.water = longest(lines(row.lake))
            map.lakes = longest(lines(row.lake).flatMap(query.removingEdges))
        }
        return map
    }

    private static func longest(_ lines: [BaseMap.Line]) -> [BaseMap.Line] {
        var pointCount = 0
        return lines.sorted { $0.count > $1.count }
            .prefix { line in
                pointCount += line.count
                return pointCount <= maximumPointCount
            }
    }

    /// Such as `San_Francisco,-122.420,37.779`. A name can contain commas itself.
    private static func town(_ text: Substring) -> BaseMap.Town? {
        let fields = text.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count > 2, let longitude = Double(fields[fields.count - 2]),
            let latitude = Double(fields[fields.count - 1]),
            let coordinate = Coordinate(latitude: latitude, longitude: longitude)
        else { return nil }
        let name = fields.dropLast(2).joined(separator: ",").replacing("_", with: " ")
        return name.isEmpty ? nil : BaseMap.Town(name: name, coordinate: coordinate)
    }
}

/// The SQL for the parts of a map.
///
/// The result is a single row. Lines are simplified to what the scale of the map can show, encoded as polylines and joined
/// with spaces, which are not part of the polyline alphabet.
struct BaseMapQuery {
    /// The precision of the encoded lines.
    let decimals: Int
    private let radius: Double
    private let box: BoundingBox
    /// In degrees.
    private let tolerance: Double

    init(_ map: BaseMap) {
        radius = Double(map.radius)
        box = map.bounds
        decimals = map.radius > 10 ? 3 : 4
        tolerance = radius * 5e-5
    }

    /// Splits an outline where it runs along the edge of the box. There, the area was only cut off by the query.
    func removingEdges(from outline: BaseMap.Line) -> [BaseMap.Line] {
        var lines: [BaseMap.Line] = []
        var line: BaseMap.Line = []
        for point in outline {
            if let last = line.last, isEdge(from: last, to: point) {
                lines.append(line)
                line = []
            }
            line.append(point)
        }
        return (lines + [line]).filter { $0.count > 1 }
    }

    private func isEdge(from start: Coordinate, to end: Coordinate) -> Bool {
        // The server rounds the points.
        let tolerance = pow(10, -Double(decimals))
        func isEdge(_ distance: (Coordinate) -> Degrees) -> Bool {
            abs(distance(start)) < tolerance && abs(distance(end)) < tolerance
        }
        return isEdge { $0.latitude - box.south } || isEdge { $0.latitude - box.north }
            || isEdge { signedDegrees($0.longitude - box.west) }
            || isEdge { signedDegrees($0.longitude - box.west - box.width) }
    }

    func url(for part: BaseMap.Part) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "postpass.geofabrik.de"
        components.path = "/api/interpreter"
        let sql = sql(for: part).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // `URLQueryItem` leaves a plus sign as it is, and the server would read it as a space.
        let data = sql.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        components.percentEncodedQuery = "options%5Bgeojson%5D=false&data=" + data
        guard let url = components.url else { preconditionFailure("The URL is not valid.") }
        return url
    }

    func sql(for part: BaseMap.Part) -> String {
        switch part {
        case .shoresAndTowns: shoresAndTowns
        case .roads: roads
        case .lakes: lakes
        }
    }

    private var area: String {
        let corners = [box.west, box.south, box.west + box.width, box.north].map(Self.number).joined(separator: ", ")
        return "WITH area AS (SELECT ST_MakeEnvelope(\(corners), 4326) AS box)"
    }

    private static func number(_ value: Double) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        return value.formatted(.number.precision(.fractionLength(0...5)).grouping(.never).locale(locale))
    }

    private var shoresAndTowns: String {
        """
        \(area)
        SELECT
            (
                SELECT string_agg(ST_AsEncodedPolyline(line, \(decimals)), ' ')
                FROM (
                    SELECT (ST_Dump(ST_Boundary(ST_Simplify(
                        ST_Union(ST_ClipByBox2D(geom, box::box2d)), \(Self.number(tolerance))
                    )))).geom AS line
                    FROM land_polygons, area WHERE geom && box
                ) AS lines
                WHERE ST_NPoints(line) > 3 AND ST_Length(line) > \(Self.number(tolerance * 12))
            ) AS shores,
            (
                SELECT string_agg(entry, ' ')
                FROM (
                    SELECT replace(coalesce(tags->>'name:en', tags->>'name'), ' ', '_')
                        || ',' || round(ST_X(geom)::numeric, 3) || ',' || round(ST_Y(geom)::numeric, 3) AS entry
                    FROM postpass_point, area
                    WHERE geom && box AND (tags @> '{"place":"city"}' OR tags @> '{"place":"town"}')
                    ORDER BY tags->>'place', lpad(coalesce(tags->>'population', ''), 9, '0') DESC LIMIT 24
                ) AS towns
            ) AS town
        """
    }

    /// Freeways, and on closer maps also smaller roads. The two directions of a freeway are separate lines, and one is enough.
    private var roads: String {
        let kinds =
            radius > 50 ? ["motorway"] : radius > 10 ? ["motorway", "trunk"] : ["motorway", "trunk", "primary"]
        let isShown = kinds.map { "tags @> '{\"highway\":\"\($0)\"}'" }.joined(separator: " OR ")
        return """
            \(area)
            SELECT string_agg(ST_AsEncodedPolyline(line, \(decimals)), ' ') AS road
            FROM (
                SELECT (ST_Dump(ST_Simplify(
                    ST_LineMerge(ST_Collect(ST_ClipByBox2D(geom, box::box2d))), \(Self.number(tolerance))
                ))).geom AS line
                FROM postpass_line, area
                WHERE geom && box AND (\(isShown))
                    AND ST_Azimuth(ST_StartPoint(ST_GeometryN(geom, 1)), ST_EndPoint(ST_GeometryN(geom, 1)))
                        BETWEEN 0.4 AND 0.4 + pi()
            ) AS roads
            WHERE ST_Length(line) > \(Self.number(tolerance * 8))
            """
    }

    /// Lakes that are large for the scale of the map, without long and narrow ones.
    private var lakes: String {
        """
        \(area)
        SELECT string_agg(ST_AsEncodedPolyline(line, \(decimals)), ' ') AS lake
        FROM (
            SELECT (ST_Dump(ST_Boundary(ST_Simplify(
                ST_Union(ST_ClipByBox2D(geom, box::box2d)), \(Self.number(tolerance))
            )))).geom AS line
            FROM postpass_polygon, area
            WHERE geom && box AND area_m2 > \(max(1_500_000, Int(radius * radius * 3200)))
                AND tags @> '{"natural":"water"}'
                AND area_m2 > \(Int((radius * 5.6).rounded())) * ST_Perimeter(geom::geography)
        ) AS lakes
        WHERE ST_NPoints(line) > 3 AND ST_Length(line) > \(Self.number(tolerance * 12))
        """
    }
}
