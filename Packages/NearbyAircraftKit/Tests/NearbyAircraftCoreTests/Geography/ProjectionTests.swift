import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Local projection")
struct LocalProjectionTests {
    @Test("converts points to coordinates and back anywhere in the world")
    func convertsBothWays() {
        var random = SeededGenerator(seed: 1)
        for _ in 0..<2000 {
            let projection = LocalProjection(center: Coordinate.random(maximumLatitude: 85, using: &random))
            let point = LocalPoint(
                x: Double.random(in: -120...120, using: &random),
                y: Double.random(in: -120...120, using: &random)
            )
            // Beyond a pole there is nothing to return to.
            guard abs(projection.center.latitude + point.y / 60) < 90 else { continue }
            let result = projection.point(of: projection.coordinate(of: point))
            #expect(abs(result.x - point.x) < 1e-6)
            #expect(abs(result.y - point.y) < 1e-6)
        }
    }
}

@Suite("Mercator projection")
struct MercatorProjectionTests {
    @Test("converts points to coordinates and back")
    func convertsBothWays() {
        var random = SeededGenerator(seed: 5)
        for _ in 0..<2000 {
            let projection = MercatorProjection(center: .random(maximumLatitude: 75, using: &random))
            let coordinate = Coordinate(
                clampingLatitude: projection.center.latitude + .random(in: -10...10, using: &random),
                longitude: projection.center.longitude + .random(in: -60...60, using: &random)
            )
            let result = projection.coordinate(of: projection.point(of: coordinate))
            #expect(result.distance(to: coordinate) < 1e-6)
        }
    }

    @Test("has the scale of nautical miles at its center")
    func hasUnitScale() throws {
        let projection = MercatorProjection(center: Coordinate(clampingLatitude: 60, longitude: 10))
        let north = projection.point(of: Coordinate(clampingLatitude: 60.01, longitude: 10))
        let east = projection.point(of: Coordinate(clampingLatitude: 60, longitude: 10.02))
        #expect(abs(north.y - 0.6) < 1e-3)
        #expect(abs(east.x - 0.6) < 1e-9)
        #expect(projection.scale(at: 60) == 1)
        #expect(projection.scale(at: 70) > 1.4)
    }
}
