import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Scope background")
struct ScopeBackgroundTests {
    private static let screen = ScopeLayout.Screen(size: CGSize(width: 440, height: 956), topInset: 62, bottomInset: 96)

    /// - Parameter points: Relative to San Francisco, in miles.
    private static func line(_ points: [(Double, Double)]) -> BaseMap.Line {
        let projection = LocalProjection(center: .sanFrancisco)
        return points.map { projection.coordinate(of: LocalPoint(x: $0, y: $1)) }
    }

    /// Everything east of the user is land, with a lake in it.
    private static var map: BaseMap {
        var map = BaseMap(center: .sanFrancisco, radius: 25)
        map.land = [line([(0, -30), (30, -30), (30, 30), (0, 30), (0, -30)])]
        map.water = [line([(4, 4), (10, 4), (10, 10), (4, 10), (4, 4)])]
        return map
    }

    private func background(
        of map: BaseMap? = map,
        around location: Coordinate = .sanFrancisco,
        range: NauticalMiles = 25,
        units: UnitSystem = .aviation
    ) -> ScopeBackground {
        ScopeBackground(
            .init(location: location, layout: ScopeLayout(Self.screen, range: range), map: map, units: units)
        )
    }

    /// Returns the echoes of the ground, relative to the user in miles.
    private func echoes(of background: ScopeBackground) -> [LocalPoint] {
        let viewport = background.layout.viewport
        return background.ground.shapes.filter { shape in
            if case .line(_, isRounded: false) = shape.style { true } else { false }
        }.flatMap(\.elements).compactMap(\.end).map { point in
            LocalPoint(
                x: (point.x - viewport.center.x) / viewport.pointsPerMile,
                y: (viewport.center.y - point.y) / viewport.pointsPerMile
            )
        }
    }

    @Test("has echoes of the ground only where land is")
    func reflectsLand() {
        let echoes = echoes(of: background())
        #expect(echoes.count > 5000)
        #expect(echoes.allSatisfy { $0.x > -0.3 })
        #expect(!echoes.contains { (4.3...9.7).contains($0.x) && (4.3...9.7).contains($0.y) })
        #expect(self.echoes(of: background(of: nil)).isEmpty)
    }

    @Test("draws the echoes of the ground across the beam")
    func drawsArcs() {
        let ends = echoes(of: background())
        #expect(ends.count.isMultiple(of: 2))
        let areAcross = stride(from: 0, to: ends.count, by: 2).allSatisfy { index in
            let (start, end) = (ends[index], ends[index + 1])
            // Then both are as far away from the antenna.
            return abs(start.distance - end.distance) < 1e-6
        }
        #expect(areAcross)
    }

    @Test("looks the same every time")
    func isReproducible() {
        #expect(background().ground.shapes.map(\.elements) == background().ground.shapes.map(\.elements))
    }

    @Test("has stronger echoes where many roads run close together")
    func reflectsTowns() {
        var map = Self.map
        map.roads = (0..<20).map { Self.line([(2, -12 + Double($0) * 0.2), (8, -12 + Double($0) * 0.2)]) }
        func strength(of map: BaseMap) -> Double {
            let background = background(of: map)
            let viewport = background.layout.viewport
            let town = CGRect(
                origin: viewport.point(of: LocalPoint(x: 2, y: -8)),
                size: CGSize(width: 6 * viewport.pointsPerMile, height: 4 * viewport.pointsPerMile)
            )
            return background.ground.shapes.reduce(0) { sum, shape in
                guard case .line(_, isRounded: false) = shape.style else { return sum }
                return sum + shape.opacity * Double(shape.elements.compactMap(\.end).count(where: town.contains))
            }
        }
        #expect(strength(of: map) > 1.3 * strength(of: Self.map))
    }

    @Test("lights the towns in another color than the country")
    func lightsTowns() {
        var map = Self.map
        map.roads = (0..<20).map { Self.line([(2, -12 + Double($0) * 0.2), (8, -12 + Double($0) * 0.2)]) }
        func colors(of map: BaseMap) -> Set<LineDrawing.Color> {
            Set(
                background(of: map).ground.shapes.compactMap { shape in
                    if case .line(_, isRounded: false) = shape.style { shape.color } else { nil }
                }
            )
        }
        #expect(colors(of: Self.map).count == 1)
        #expect(colors(of: map).count == 2)
    }

    @Test("draws the water below the land")
    func drawsWater() {
        let shapes = background().surface.shapes
        #expect(shapes.first?.color == .water)
        #expect(shapes.contains { $0.color == .background && $0.style == .area })
        #expect(background(of: nil).surface.shapes.isEmpty)
    }

    @Test("writes the names without any overlap, and those of the largest towns in the largest letters")
    func placesNames() {
        var map = Self.map
        var random = SeededGenerator(seed: 4)
        map.towns = (0..<40).map { index in
            let place = Self.line([(.random(in: -14...14, using: &random), .random(in: -20...20, using: &random))])[0]
            return BaseMap.Town(name: "Town \(index)", coordinate: place)
        }
        let background = background(of: map)
        let frames = background.nameFrames
        #expect(frames.count > 10)
        for (index, frame) in frames.enumerated() {
            #expect(!frames[..<index].contains { $0.intersects(frame) })
            #expect(background.layout.viewport.bounds.contains(frame))
            #expect(!frame.intersects(background.layout.leadingCaption))
            #expect(!frame.intersects(background.layout.trailingCaption))
        }
        let largestHeight: CGFloat = 10.8
        #expect(frames.map(\.height).max() == largestHeight)
    }

    @Test("has range rings at round distances", arguments: zip(UnitSystem.allCases, [5.0, 9.26 / 1.852, 5 / 1.15078]))
    func drawsRings(units: UnitSystem, distance: NauticalMiles) throws {
        let background = background(units: units)
        let viewport = background.layout.viewport
        let rings = try #require(background.overlay.shapes.first { $0.style == .line(width: 0.6) })
        let radii = rings.elements.compactMap { element -> Double? in
            guard case .move(let point) = element else { return nil }
            return (point.x - viewport.center.x) / viewport.pointsPerMile * units.distance(1).value
        }
        #expect(try #require(radii.first) > 0)
        #expect(radii.allSatisfy { abs($0.remainder(dividingBy: radii[0])) < 0.001 })
        #expect([1, 2, 5, 10, 20, 50].contains { abs(radii[0] - $0) < 0.001 })
    }

    @Test("knows the name of the closest town")
    func namesPlace() {
        #expect(background().placeName == "San Francisco")
        var map = Self.map
        map.towns = [BaseMap.Town(name: "Daly City", coordinate: Self.line([(0.1, 0)])[0])]
        #expect(background(of: map).placeName == "Daly City")
    }

    @Test("fits on every screen", arguments: [(320.0, 480.0), (375, 667), (440, 956), (1024, 1366)])
    func fitsScreen(width: Double, height: Double) {
        let layout = ScopeLayout(
            .init(size: CGSize(width: width, height: height), topInset: 62, bottomInset: 90),
            range: 25
        )
        let areas = [layout.viewport.bounds, layout.sideView, layout.list]
        for (upper, lower) in zip(areas, areas.dropFirst()) { #expect(upper.maxY <= lower.minY) }
        #expect(layout.list.maxY <= height - 90)
        #expect(layout.viewport.bounds.contains(layout.viewport.center))
        #expect(layout.viewport.bounds.height > 0.4 * height)
    }

    @Test("uses the whole width in landscape, but writes nothing beside the camera")
    func fitsLandscape() {
        let layout = ScopeLayout(
            .init(size: CGSize(width: 874, height: 402), topInset: 0, bottomInset: 80, sideInset: 62),
            range: 25
        )
        #expect(layout.viewport.center.x == 437)
        #expect(layout.viewport.bounds.width == 874)
        for area in [layout.sideView, layout.list, layout.leadingCaption, layout.trailingCaption] {
            #expect(area.minX >= 62)
            #expect(area.maxX <= 874 - 62)
        }
        #expect(layout.leadingCaption.maxX < layout.trailingCaption.minX)
    }
}
