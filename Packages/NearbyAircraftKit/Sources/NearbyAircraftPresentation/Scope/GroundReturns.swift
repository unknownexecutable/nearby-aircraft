import Foundation
import NearbyAircraftCore

/// What a radar gets back from the ground: short arcs wherever its beam meets land, strongest at the shores and in towns.
struct GroundReturns {
    /// How bright the arcs of each level are.
    static let opacities = [0.2, 0.3, 0.42, 0.55, 0.7, 0.86]

    /// One group of arcs for each of the ``opacities``.
    typealias Levels = [[LineDrawing.Element]]
    let country: Levels
    let towns: Levels

    private static let ringDistance = 2.05

    /// - Parameters:
    ///   - land: The outlines of the land and of the lakes in it on the screen.
    ///   - roads: Where many of them run close together is a town.
    init(from land: [[CGPoint]], _ roads: [[CGPoint]], in viewport: ScopeViewport) {
        let land = AreaMask(land, height: viewport.bounds.maxY)
        let roads = RoadDensity(roads, size: viewport.bounds.size)
        let center = viewport.center
        var random = RandomSequence(seed: 11)
        var country = Levels(repeating: [], count: Self.opacities.count)
        var towns = country
        for distance in stride(from: 5, to: viewport.radius, by: Self.ringDistance) {
            // The beam is wider far away.
            let pitch = 2.7 + min(distance, 260) * 0.013
            let count = max(6, (2 * .pi * distance / pitch).rounded())
            let offset = random.next()
            for index in stride(from: 0, to: count, by: 1) {
                let angle = (index + offset + 0.6 * random.next()) * 2 * .pi / count
                let (dx, dy) = (cos(angle), sin(angle))
                let noise = random.next()
                let (x, y) = (center.x + distance * dx, center.y + distance * dy)
                guard viewport.contains(CGPoint(x: x, y: y), margin: 4), land.contains(x, y) else { continue }
                let isShore = !land.contains(x - dx * 4.5, y - dy * 4.5)
                let density = roads.density(x, y)
                let strength =
                    0.32 + 0.46 * Noise.value(x * 0.043 + 9, y * 0.043) + 0.36 * Noise.value(x * 0.16, y * 0.16 + 5)
                    + 0.55 * density + (isShore ? 0.4 : 0) + 0.14
                    * Noise.value(angle * 11, distance * 0.012)
                    - 0.1 * distance / viewport.radius + 0.3 * (noise - 0.5)
                guard strength > 0.1 else { continue }
                let level = min(country.count - 1, Int((strength - 0.1) / 0.175))
                let length = pitch * (0.3 + 0.42 * min(1, strength)) / 2
                let arc = [LineDrawing.Element].line(
                    from: CGPoint(x: x + dy * length, y: y - dx * length),
                    to: CGPoint(x: x - dy * length, y: y + dx * length)
                )
                // Without a border, because a town becomes thinner toward its edge.
                if density + 0.4 * (noise - 0.5) > 0.3 { towns[level] += arc } else { country[level] += arc }
            }
        }
        (self.country, self.towns) = (country, towns)
    }
}

/// Tells quickly whether a point is inside of polygons. A polygon in another one is a hole.
private struct AreaMask {
    /// Where the outlines cross each row of pixels, from left to right.
    private var rows: [[Double]]

    private static let rowHeight = 2.0

    init(_ polygons: [[CGPoint]], height: Double) {
        rows = Array(repeating: [], count: max(1, Int((height / Self.rowHeight).rounded(.up)) + 1))
        for polygon in polygons {
            for (start, end) in zip(polygon, polygon.dropFirst()) where start.y != end.y {
                let first = max(0, (min(start.y, end.y) / Self.rowHeight).rounded(.up))
                let last = min(Double(rows.count - 1), (max(start.y, end.y) / Self.rowHeight).rounded(.up) - 1)
                for row in stride(from: first, through: last, by: 1) {
                    let fraction = (row * Self.rowHeight - start.y) / (end.y - start.y)
                    rows[Int(row)].append(start.x + (end.x - start.x) * fraction)
                }
            }
        }
        for index in rows.indices { rows[index].sort() }
    }

    func contains(_ x: Double, _ y: Double) -> Bool {
        let row = Int((y / Self.rowHeight).rounded())
        guard rows.indices.contains(row) else { return false }
        return !rows[row].partitionPoint { $0 < x }.isMultiple(of: 2)
    }
}

/// Towns are where the large roads run close together.
private struct RoadDensity {
    private let columnCount: Int
    private let rowCount: Int
    private var cells: [Double]

    private static let cellSize = 18.0

    init(_ roads: [[CGPoint]], size: CGSize) {
        columnCount = Int(size.width / Self.cellSize) + 3
        rowCount = Int(size.height / Self.cellSize) + 3
        cells = Array(repeating: 0, count: columnCount * rowCount)
        for road in roads {
            for (start, end) in zip(road, road.dropFirst()) {
                let count = (hypot(end.x - start.x, end.y - start.y) / 4).rounded(.up)
                for index in stride(from: 0, to: count, by: 1) {
                    let fraction = index / count
                    let x = Int(((start.x + (end.x - start.x) * fraction) / Self.cellSize).rounded())
                    let y = Int(((start.y + (end.y - start.y) * fraction) / Self.cellSize).rounded())
                    guard (0..<columnCount).contains(x), (0..<rowCount).contains(y) else { continue }
                    cells[y * columnCount + x] += 0.09
                }
            }
        }
    }

    /// Returns a number from 0 to 1.
    func density(_ x: Double, _ y: Double) -> Double {
        let (x, y) = (x / Self.cellSize, y / Self.cellSize)
        guard x >= 0, y >= 0, Int(x) < columnCount - 1, Int(y) < rowCount - 1 else { return 0 }
        func cell(_ dx: Int, _ dy: Int) -> Double { min(1, cells[(Int(y) + dy) * columnCount + Int(x) + dx]) }
        let (a, b) = (x - x.rounded(.down), y - y.rounded(.down))
        return (cell(0, 0) * (1 - a) + cell(1, 0) * a) * (1 - b) + (cell(0, 1) * (1 - a) + cell(1, 1) * a) * b
    }
}

private enum Noise {
    /// A smooth surface through random heights from -0.5 to 0.5 at all points with whole coordinates.
    static func value(_ x: Double, _ y: Double) -> Double {
        func height(_ x: Double, _ y: Double) -> Double {
            RandomSequence.number(for: UInt64(bitPattern: Int64(x)), UInt64(bitPattern: Int64(y))) - 0.5
        }
        let (column, row) = (x.rounded(.down), y.rounded(.down))
        func smooth(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        let (a, b) = (smooth(x - column), smooth(y - row))
        let top = height(column, row) * (1 - a) + height(column + 1, row) * a
        let bottom = height(column, row + 1) * (1 - a) + height(column + 1, row + 1) * a
        return top * (1 - b) + bottom * b
    }
}
