import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Map viewport")
struct MapViewportTests {
    private let losAngeles = Coordinate(clampingLatitude: 34, longitude: -118)
    private let phone = CGSize(width: 400, height: 800)

    private func randomSize(_ random: inout SeededGenerator) -> CGSize {
        CGSize(width: .random(in: 200...1200, using: &random), height: .random(in: 200...1200, using: &random))
    }

    private func randomPoint(in size: CGSize, _ random: inout SeededGenerator) -> CGPoint {
        CGPoint(x: .random(in: 0...size.width, using: &random), y: .random(in: 0...size.height, using: &random))
    }

    private func randomViewport(_ random: inout SeededGenerator) -> MapViewport {
        MapViewport(
            center: .random(maximumLatitude: 80, using: &random),
            pointsPerDegree: exp2(.random(in: 0...14, using: &random)),
            size: randomSize(&random)
        )
    }

    /// A viewport that is far away from all limits.
    private func zoomedViewport(_ random: inout SeededGenerator) -> MapViewport {
        MapViewport(
            center: .random(maximumLatitude: 60, using: &random),
            pointsPerDegree: exp2(.random(in: 6...12, using: &random)),
            size: phone
        )
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

    // MARK: Visible area

    @Test("shows a circle around a location, with north at the top")
    func showsCircle() {
        let viewport = MapViewport(around: losAngeles, radius: 20, size: phone)
        #expect(viewport.point(of: losAngeles) == CGPoint(x: 200, y: 400))
        #expect(abs(viewport.milesPerPoint - 0.1) < 1e-12)
        #expect(viewport.coordinate(at: CGPoint(x: 200, y: 0)).latitude > 34)
        #expect(viewport.coordinate(at: CGPoint(x: 400, y: 400)).longitude > -118)
        #expect(abs(losAngeles.distance(to: viewport.coordinate(at: CGPoint(x: 300, y: 400))) - 10) < 0.02)
    }

    @Test("converts screen positions to coordinates and back")
    func convertsBothWays() {
        var random = SeededGenerator(seed: 41)
        for _ in 0..<3000 {
            let viewport = randomViewport(&random)
            let point = randomPoint(in: viewport.size, &random)
            let coordinate = viewport.coordinate(at: point)
            // On a map that goes around the whole world, a location can appear twice.
            guard viewport.boundingBox.width < 360 else { continue }
            #expect(distance(viewport.point(of: coordinate), point) < 1e-5, "\(viewport): \(point)")
            #expect(viewport.boundingBox.expanded(by: 0.001).contains(coordinate), "\(viewport): \(coordinate)")
        }
    }

    @Test("repeats the world when it is narrower than the screen")
    func repeatsWorld() {
        let projection = MercatorProjection(center: Coordinate(clampingLatitude: 0, longitude: 0))
        func origins(longitude: Degrees, pointsPerDegree: Double) -> [Double] {
            let center = Coordinate(clampingLatitude: 0, longitude: longitude)
            let viewport = MapViewport(center: center, pointsPerDegree: pointsPerDegree, size: phone)
            return viewport.placements(of: projection).map { Double($0.origin.x) }
        }
        #expect(origins(longitude: 0, pointsPerDegree: 10) == [200])
        // The world is 1,080 points wide, and the antimeridian is 110 points from the left edge.
        #expect(origins(longitude: -150, pointsPerDegree: 3) == [-430, 650])
    }

    @Test("always fills the screen with the world, however it is moved, zoomed and rotated")
    func fillsScreen() {
        var random = SeededGenerator(seed: 44)
        for _ in 0..<60 {
            var viewport = randomViewport(&random)
            for _ in 0..<40 {
                switch Int.random(in: 0...2, using: &random) {
                case 0:
                    let translation = randomSize(&random)
                    viewport = viewport.panned(
                        by: CGSize(width: 700 - translation.width, height: 700 - translation.height)
                    )
                case 1:
                    let factor = exp2(Double.random(in: -3...2, using: &random))
                    viewport = viewport.zoomed(by: factor, at: randomPoint(in: viewport.size, &random))
                default: viewport = viewport.resized(to: randomSize(&random))
                }
                #expect(viewport.size.width / viewport.pointsPerDegree <= 360 + 1e-9)
                #expect(viewport.boundingBox.north <= 85 + 1e-6, "\(viewport)")
                #expect(viewport.boundingBox.south >= -85 - 1e-6, "\(viewport)")
            }
        }
    }

    @Test("moves the center if there would be nothing at an edge")
    func staysBelowPole() {
        let viewport = MapViewport(around: Coordinate(clampingLatitude: 84, longitude: 10), radius: 500, size: phone)
        #expect(abs(viewport.boundingBox.north - 85) < 1e-6)
        #expect(viewport.boundingBox.contains(Coordinate(clampingLatitude: 80, longitude: 10)))
    }

    @Test("has a valid scale before the first layout")
    func acceptsEmptySize() {
        let viewport = MapViewport(around: losAngeles, radius: 20, size: .zero)
        #expect(MapViewport.scaleRange.contains(viewport.pointsPerDegree))
        #expect(viewport.center == losAngeles)
    }

    // MARK: Gestures

    @Test("keeps the location under a finger while the map is panned")
    func pans() {
        var random = SeededGenerator(seed: 43)
        for _ in 0..<2000 {
            let viewport = zoomedViewport(&random)
            let start = randomPoint(in: phone, &random)
            let translation = CGSize(
                width: .random(in: -100...100, using: &random),
                height: .random(in: -100...100, using: &random)
            )
            let end = viewport.panned(by: translation).point(of: viewport.coordinate(at: start))
            #expect(distance(end, CGPoint(x: start.x + translation.width, y: start.y + translation.height)) < 1e-5)
        }
    }

    @Test("keeps the location between two fingers while the map is zoomed")
    func zooms() {
        var random = SeededGenerator(seed: 45)
        for _ in 0..<2000 {
            let viewport = zoomedViewport(&random)
            let anchor = randomPoint(in: phone, &random)
            let factor = exp2(Double.random(in: -2...2, using: &random))
            let zoomed = viewport.zoomed(by: factor, at: anchor)
            #expect(distance(zoomed.point(of: viewport.coordinate(at: anchor)), anchor) < 1e-5)

            let other = viewport.coordinate(at: CGPoint(x: anchor.x + 10, y: anchor.y + 5))
            let expected = CGPoint(x: anchor.x + 10 * factor, y: anchor.y + 5 * factor)
            #expect(distance(zoomed.point(of: other), expected) < 1e-4, "Everything grows by the factor.")
        }
    }

    @Test("limits the scale")
    func limitsScale() {
        let viewport = MapViewport(center: losAngeles, pointsPerDegree: 500, size: phone)
        let center = CGPoint(x: 200, y: 400)
        let closest = viewport.zoomed(by: 1e9, at: center)
        #expect(closest.pointsPerDegree == MapViewport.scaleRange.upperBound)
        #expect(closest.center.distance(to: losAngeles) < 1e-9)

        let widest = viewport.zoomed(by: 1e-9, at: center)
        #expect(abs(widest.boundingBox.north - 85) < 1e-9)
        #expect(abs(widest.boundingBox.south + 85) < 1e-9)
        #expect(widest.zoomed(by: 0.5, at: .zero) == widest)

        let wideScreen = MapViewport(center: losAngeles, pointsPerDegree: 0, size: CGSize(width: 900, height: 400))
        #expect(wideScreen.boundingBox.width == 360)
    }

    // MARK: Pictures

    @Test("tells where a picture for another viewport belongs on the screen")
    func placesPictures() {
        var random = SeededGenerator(seed: 42)
        for _ in 0..<2000 {
            let old = zoomedViewport(&random)
            let new = old.panned(by: CGSize(width: 90, height: -140)).zoomed(
                by: 1.7,
                at: randomPoint(in: phone, &random)
            )
            let coordinate = new.coordinate(at: randomPoint(in: phone, &random))
            let actual = new.placement(of: old.projection).point(old.projection.point(of: coordinate))
            #expect(distance(actual, new.point(of: coordinate)) < 1e-5)
        }
    }
}
