import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Map background")
struct MapBackgroundTests {
    private let phone = CGSize(width: 400, height: 800)

    private func background(_ latitude: Degrees, _ longitude: Degrees, radius: NauticalMiles) -> MapBackground {
        let center = Coordinate(clampingLatitude: latitude, longitude: longitude)
        return MapBackground(for: MapViewport(around: center, radius: radius, size: phone))
    }

    @Test(
        "contains no line across the whole map, wherever the map is",
        arguments: [(52, 179.9, 900), (34.18, -118.33, 30), (20, 0, 6000), (80, 20, 700)]
            as [(Degrees, Degrees, NauticalMiles)]
    )
    func splitsLines(latitude: Degrees, longitude: Degrees, radius: NauticalMiles) {
        let background = background(latitude, longitude, radius: radius)
        #expect(background.lines.contains { $0.kind == .coast })
        let halfWidthOfWorld = 180 * 60 * cos(latitude * radiansPerDegree)
        for line in background.lines {
            for (a, b) in zip(line.points, line.points.dropFirst()) { #expect(abs(a.x - b.x) < halfWidthOfWorld) }
        }
    }

    @Test("contains the whole world wherever its center is")
    func isComplete() {
        func pointCount(_ longitude: Degrees) -> Int {
            background(20, longitude, radius: 6000).lines.reduce(0) { $0 + $1.points.count }
        }
        let count = pointCount(0)
        #expect(count > 5000)
        // A line ends at the edge of the map, so a few points can be left over.
        #expect(abs(pointCount(100) - count) < count / 100)
    }

    @Test("follows the coast within half a mile on a map of a city")
    func isAccurate() {
        let background = background(34.0083, -118.4987, radius: 5)
        // The pier in Santa Monica is at the center.
        let distance = background.lines.filter { $0.kind == .coast }.flatMap { zip($0.points, $0.points.dropFirst()) }
            .map(distanceFromCenter).min()
        #expect(distance ?? .infinity < 0.5)
    }

    private func distanceFromCenter(_ a: LocalPoint, _ b: LocalPoint) -> NauticalMiles {
        let (dx, dy) = (b.x - a.x, b.y - a.y)
        let share = (-(a.x * dx + a.y * dy) / (dx * dx + dy * dy)).clamped(to: 0...1)
        return hypot(a.x + share * dx, a.y + share * dy)
    }

    @Test("adapts its contents to the scale")
    func adaptsToScale() {
        let city = background(34.05, -118.24, radius: 20)
        #expect(city.airports.first?.iata == "LAX")
        #expect(city.airports.contains { $0.kind == .small })
        #expect(city.cities.first?.name == "Los Angeles")

        let continent = background(34.05, -118.24, radius: 900)
        #expect(continent.airports.count > 20)
        #expect(continent.airports.allSatisfy { $0.kind == .large })
        #expect(continent.lines.contains { $0.kind == .stateBorder })
        #expect(!background(20, 0, radius: 6000).lines.contains { $0.kind == .stateBorder })
    }

    @Test("shows the runways only where they are more than a dot")
    func showsRunways() throws {
        let airport = background(33.94, -118.41, radius: 5)
        let runways = airport.lines.filter { $0.kind == .runway }
        // Los Angeles has four parallel runways.
        #expect(runways.count >= 4)
        for runway in runways {
            let (start, end) = (try #require(runway.points.first), try #require(runway.points.last))
            #expect((0.2...2.2).contains(hypot(end.x - start.x, end.y - start.y)))
        }
        #expect(!background(33.94, -118.41, radius: 100).lines.contains { $0.kind == .runway })
    }

    @Test("shows a runway from end to end, not only from one displaced threshold to the other")
    func showsWholeRunway() {
        let kennedy = background(40.64, -73.78, radius: 5)
        let lengths = kennedy.lines.filter { $0.kind == .runway }.map { runway in
            hypot(runway.points[1].x - runway.points[0].x, runway.points[1].y - runway.points[0].y)
        }
        #expect(abs((lengths.max() ?? 0) * feetPerNauticalMile - 14_511) < 60)
    }

    @Test("covers the map for which it was created, wherever that is")
    func coversOwnViewport() {
        var random = SeededGenerator(seed: 21)
        for scale in stride(from: 0.0, through: 14, by: 0.25) {
            let viewport = MapViewport(
                center: .random(maximumLatitude: 89, using: &random),
                pointsPerDegree: exp2(scale),
                size: CGSize(
                    width: .random(in: 300...900, using: &random),
                    height: .random(in: 300...900, using: &random)
                )
            )
            #expect(MapBackground(for: viewport).covers(viewport), "\(viewport)")
            #expect(MapBackground.world.contains(viewport), "\(viewport)")
        }
    }

    @Test("can be used while the map is moved or zoomed a little")
    func coversNearbyViewports() {
        let center = Coordinate(clampingLatitude: 48, longitude: 11)
        let viewport = MapViewport(around: center, radius: 50, size: phone)
        let background = MapBackground(for: viewport)
        let middle = CGPoint(x: 200, y: 400)
        #expect(background.covers(viewport))
        #expect(background.covers(viewport.panned(by: CGSize(width: 40, height: -40))))
        #expect(background.covers(viewport.zoomed(by: 1.2, at: middle)))
        #expect(!background.covers(viewport.panned(by: CGSize(width: 1000, height: 0))))
        #expect(!background.covers(viewport.zoomed(by: 8, at: middle)))
    }
}
