import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Area plan")
struct AreaPlanTests {
    private let losAngeles = Coordinate(clampingLatitude: 34.05, longitude: -118.24)
    private let size = CGSize(width: 400, height: 800)

    @Test("covers every visible location, wherever the user looks")
    func coversMap() {
        var random = SeededGenerator(seed: 51)
        for _ in 0..<120 {
            let size = CGSize(
                width: .random(in: 300...900, using: &random),
                height: .random(in: 300...900, using: &random)
            )
            let viewport = MapViewport(
                center: .random(maximumLatitude: 80, using: &random),
                pointsPerDegree: exp2(.random(in: 2...13, using: &random)),
                size: size
            )
            let plan = AreaPlan(for: viewport, maximumCount: 10_000)
            #expect(Set(plan.areas).count == plan.areas.count)
            #expect(plan.areas.allSatisfy { $0.radius <= AreaPlan.maximumRadius })
            for _ in 0..<40 {
                let point = CGPoint(
                    x: .random(in: 0...size.width, using: &random),
                    y: .random(in: 0...size.height, using: &random)
                )
                let location = viewport.coordinate(at: point)
                #expect(plan.areas.contains { $0.contains(location) }, "\(viewport): \(location)")
            }
        }
    }

    @Test("keeps the circle of a small map while the map moves a little")
    func keepsCircle() throws {
        let viewport = MapViewport(around: losAngeles, radius: 20, size: size)
        let first = AreaPlan(for: viewport, maximumCount: 24)
        func areas(for viewport: MapViewport) -> [CoverageArea] {
            AreaPlan(for: viewport, maximumCount: 24, previous: first).areas
        }
        let center = CGPoint(x: 200, y: 400)
        #expect(areas(for: viewport.panned(by: CGSize(width: 20, height: -15))) == first.areas)
        #expect(areas(for: viewport.panned(by: CGSize(width: 300, height: 0))) != first.areas)
        #expect(areas(for: viewport.zoomed(by: 1.5, at: center)) == first.areas)
        let closer = areas(for: viewport.zoomed(by: 4, at: center))
        #expect(try #require(closer.first).radius < (try #require(first.areas.first)).radius / 2)
    }

    @Test("prefers areas with airports if there are too many")
    func prefersTraffic() {
        let unitedStates = MapViewport(
            center: Coordinate(clampingLatitude: 38, longitude: -96),
            pointsPerDegree: 7,
            size: size
        )
        let plan = AreaPlan(for: unitedStates, maximumCount: 12)
        #expect(plan.areas.count == 12)
        for area in plan.areas {
            let airports = Atlas.bundled.airports(
                in: BoundingBox(around: area.center, radius: area.radius),
                atLeast: .medium,
                limit: 100
            )
            #expect(airports.count > 5, "\(area.center) is over the empty ocean.")
        }
    }
}

@Suite("Area grid")
struct AreaGridTests {
    @Test("covers the whole world")
    func coversWorld() {
        let world = BoundingBox(south: -90, north: 90, west: -180, width: 360)
        #expect((1000..<1500).contains(AreaGrid.cells(intersecting: world).count))
        var random = SeededGenerator(seed: 52)
        for _ in 0..<20_000 {
            // Evenly distributed on the sphere.
            let location = Coordinate(
                clampingLatitude: asin(.random(in: -1...1, using: &random)) / radiansPerDegree,
                longitude: .random(in: -180...180, using: &random)
            )
            let cell = AreaGrid.cell(at: location)
            #expect(cell.area.contains(location), "\(location)")
            #expect(AreaGrid.cells(intersecting: BoundingBox(around: location, radius: 0.01)).contains(cell))
        }
    }

    @Test("is symmetric to the equator")
    func isSymmetric() {
        for row in 0..<AreaGrid.rowCount {
            #expect(AreaGrid.columnCount(ofRow: row) == AreaGrid.columnCount(ofRow: AreaGrid.rowCount - 1 - row))
        }
    }
}
