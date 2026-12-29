import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Bounding box")
struct BoundingBoxTests {
    private func coordinate(_ latitude: Degrees, _ longitude: Degrees) -> Coordinate {
        Coordinate(clampingLatitude: latitude, longitude: longitude)
    }

    @Test("contains what is inside, also across the antimeridian")
    func containsCoordinates() {
        let box = BoundingBox(south: 10, north: 20, west: 170, width: 30)
        for inside in [coordinate(10, 170), coordinate(15, 180), coordinate(20, -160)] {
            #expect(box.contains(inside), "\(inside)")
        }
        for outside in [coordinate(9, 180), coordinate(21, 180), coordinate(15, 169), coordinate(15, -159)] {
            #expect(!box.contains(outside), "\(outside)")
        }
    }

    @Test("around a circle contains every location in it")
    func containsCircle() {
        var random = SeededGenerator(seed: 2)
        for _ in 0..<3000 {
            let center = Coordinate.random(using: &random)
            let radius = Double.random(in: 0...300, using: &random)
            let coordinate = destination(
                from: center,
                heading: Double.random(in: 0...360, using: &random),
                distance: radius * Double.random(in: 0...1, using: &random)
            )
            let box = BoundingBox(around: center, radius: radius)
            #expect(box.expanded(by: 0.001).contains(coordinate), "\(center), radius \(radius): \(coordinate)")
        }
    }

    /// Returns the end of a great circle.
    private func destination(from start: Coordinate, heading: Degrees, distance: NauticalMiles) -> Coordinate {
        let heading = heading * radiansPerDegree
        let angle = distance / 60 * radiansPerDegree
        let startLatitude = start.latitude * radiansPerDegree
        let latitude = asin(sin(startLatitude) * cos(angle) + cos(startLatitude) * sin(angle) * cos(heading))
        let longitudeDifference = atan2(
            sin(heading) * sin(angle) * cos(startLatitude),
            cos(angle) - sin(startLatitude) * sin(latitude)
        )
        return Coordinate(
            clampingLatitude: latitude / radiansPerDegree,
            longitude: start.longitude + longitudeDifference / radiansPerDegree
        )
    }

    @Test("around a circle touches it on all sides")
    func surroundsCircle() {
        let box = BoundingBox(around: coordinate(60, 0), radius: 60)
        #expect(box.south == 59)
        #expect(box.north == 61)
        #expect(
            (4.0...4.2).contains(box.width),
            "At 61 degrees, a degree of longitude is half as long as at the equator."
        )
        #expect(abs(box.west + box.width / 2) < 1e-9)
    }

    @Test("spans all longitudes near a pole, and ends there")
    func includesPole() {
        let box = BoundingBox(around: coordinate(89, 30), radius: 90)
        #expect(box.north == 90)
        #expect(box.width == 360)
        #expect(box.contains(coordinate(88, -150)))
        #expect(BoundingBox(south: 80, north: 89, west: 0, width: 10).expanded(by: 60).width == 360)
    }

    @Test("can be expanded by the same distance on all sides")
    func expands() {
        let box = BoundingBox(south: -1, north: 1, west: 10, width: 5).expanded(by: 60)
        #expect(box.south == -2)
        #expect(box.north == 2)
        #expect(abs(box.west - 9) < 0.01)
        #expect(abs(box.width - 7) < 0.02)
    }

    @Test("contains another box only if it is completely inside")
    func containsBoxes() {
        let box = BoundingBox(south: 0, north: 10, west: 175, width: 10)
        #expect(box.contains(box))
        #expect(box.contains(BoundingBox(south: 1, north: 9, west: -179, width: 3)))
        #expect(!box.contains(BoundingBox(south: 1, north: 9, west: -179, width: 5)))
        #expect(!box.contains(BoundingBox(south: 1, north: 11, west: 176, width: 1)))
        #expect(BoundingBox(south: 0, north: 10, west: 0, width: 360).contains(box))
    }
}
