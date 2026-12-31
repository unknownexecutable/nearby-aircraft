import Foundation
import NearbyAircraftCore

/// What does not move on the screen of a scope: the ground, the rings and the names.
public struct ScopeBackground: Sendable, Equatable {
    /// Everything that a background depends on.
    struct Contents: Sendable, Equatable {
        /// Where the antenna is.
        var location: Coordinate
        var layout: ScopeLayout
        /// `nil` if it is not loaded yet.
        var map: BaseMap?
        var units: UnitSystem
    }

    let contents: Contents
    /// The water, and the land without its echoes.
    public let surface: LineDrawing
    /// The echoes of the ground, which become brighter when the beam meets them.
    public let ground: LineDrawing
    /// The lines on the glass.
    public let overlay: LineDrawing
    private let names: [PlaceNameLayout.Name]
    /// Of the closest town.
    public let placeName: String?

    var layout: ScopeLayout { contents.layout }
    /// The position of the antenna, as parts of the width and the height of the screen.
    public var antenna: SIMD2<Double> {
        let (center, height) = (layout.viewport.center, layout.lowerArea.maxY)
        return SIMD2(center.x / layout.viewport.bounds.width, center.y / height)
    }

    init(_ contents: Contents, atlas: Atlas = .bundled) {
        self.contents = contents
        placeName = atlas.placeName(at: contents.location, contents.map)
        let projection = LocalProjection(center: contents.location)
        (surface, ground) =
            contents.map.map { Self.drawings(of: $0, on: projection, in: contents.layout.viewport) }
            ?? (LineDrawing(), LineDrawing())

        let (viewport, units) = (contents.layout.viewport, contents.units)
        let runways = atlas.runways(around: contents.location, radius: viewport.range).runways
        let rings = Self.rings(in: viewport, units: units)
        var names = PlaceNameLayout(
            viewport,
            // The aircraft that matter most are close to the antenna.
            clearance: 26,
            avoiding: [contents.layout.leadingCaption, contents.layout.trailingCaption]
        )
        for (index, ring) in rings.enumerated() {
            // One unit is enough for all of them.
            names.place(
                index == 0 ? "\(ring.label) \(units.distanceSymbol)" : ring.label,
                onRingWithRadius: ring.radius
            )
        }
        names.place(atlas.airports(around: contents.location, radius: viewport.range), runways, on: projection)
        names.place(contents.map?.towns ?? [], on: projection)
        self.names = names.names

        var overlay = LineDrawing()
        Self.add(runways, in: viewport, to: &overlay)
        overlay.add(
            rings.flatMap { [LineDrawing.Element].circle(around: viewport.center, radius: $0.radius) },
            .line(width: 0.6),
            .phosphor,
            opacity: 0.32
        )
        overlay.add(Self.bearingMarks(in: viewport), .line(width: 0.8, isRounded: false), .phosphor, opacity: 0.72)
        Self.addAntenna(in: viewport, to: &overlay)
        self.overlay = overlay
    }

    /// Where the names are. The data blocks leave them free if they can.
    var nameFrames: [CGRect] { names.map(\.frame) }

    /// Writes the names on the glass.
    ///
    /// - Parameter covered: The indices of those that would only be visible in part.
    public func nameDrawing(without covered: Set<Int>) -> LineDrawing {
        var drawing = LineDrawing()
        for (index, name) in names.enumerated() where !covered.contains(index) { name.add(to: &drawing) }
        return drawing
    }

    private static let country = LineDrawing.Color.evening(0.5)
    /// The lights of a town at night.
    private static let town = LineDrawing.Color.evening(0.05)
    private static let shore = LineDrawing.Color.evening(0.78)

    /// The rest follows from the contents.
    public static func == (lhs: ScopeBackground, rhs: ScopeBackground) -> Bool { lhs.contents == rhs.contents }

    /// Fills the water and the land.
    static func addSurface(
        with shores: [LineDrawing.Element],
        in viewport: ScopeViewport,
        to surface: inout LineDrawing
    ) {
        // The water is what the land leaves free. It is brighter at the shore.
        surface.add(.rectangle(viewport.bounds) + shores, .area, .water, opacity: 0.6)
        for (width, opacity) in [(36.0, 0.2), (18, 0.3), (7, 0.4)] {
            surface.add(shores, .line(width: width), .water, opacity: opacity)
        }
        surface.add(shores, .area, .background)
        surface.add(shores, .area, country, opacity: 0.075)
    }

    private static func drawings(
        of map: BaseMap,
        on projection: LocalProjection,
        in viewport: ScopeViewport
    ) -> (surface: LineDrawing, ground: LineDrawing) {
        func points(_ line: BaseMap.Line) -> [CGPoint] { line.map { viewport.point(of: projection.point(of: $0)) } }
        let land = (map.land + map.water).map(points)
        let roads = (map.roads ?? []).map(points)
        let shores = land.flatMap { [LineDrawing.Element].smoothLine(through: $0) }
        let roadLines = roads.flatMap { [LineDrawing.Element].smoothLine(through: $0) }

        var surface = LineDrawing()
        addSurface(with: shores, in: viewport, to: &surface)

        var ground = LineDrawing()
        let returns = GroundReturns(from: land, roads, in: viewport)
        for (color, levels) in [(country, returns.country), (town, returns.towns)] {
            for (level, arcs) in levels.enumerated() {
                ground.add(
                    arcs,
                    .line(width: 0.88 + 0.05 * Double(level), isRounded: false),
                    color,
                    opacity: GroundReturns.opacities[level]
                )
            }
        }
        ground.add(shores, .line(width: 0.8), shore, opacity: 0.8)
        ground.add(roadLines, .line(width: 2.2), .background, opacity: 0.6)
        ground.add(roadLines, .line(width: 0.7), town, opacity: 0.5)
        return (surface, ground)
    }

    static func add(_ runways: [Runway], in viewport: ScopeViewport, to drawing: inout LineDrawing) {
        let lines = runways.flatMap { runway in
            [LineDrawing.Element].line(from: viewport.point(of: runway.ends.0), to: viewport.point(of: runway.ends.1))
        }
        drawing.add(lines, .line(width: 4, isRounded: false), .background, opacity: 0.9)
        drawing.add(lines, .line(width: 1.4, isRounded: false), .ink, opacity: 0.9)
    }

    /// Draws a cross that leaves its center free.
    private static func addAntenna(in viewport: ScopeViewport, to drawing: inout LineDrawing) {
        let cross = [0.0, 90, 180, 270].flatMap { direction in
            [LineDrawing.Element].line(
                from: viewport.point(toward: direction, distance: 2.6),
                to: viewport.point(toward: direction, distance: 7.6)
            )
        }
        drawing.add(cross, .line(width: 3.6), .background, opacity: 0.85)
        drawing.add(cross, .line(width: 1.3), .ink)
    }

    /// Returns range rings at round distances in the unit of the user.
    private static func rings(in viewport: ScopeViewport, units: UnitSystem) -> [(radius: Double, label: String)] {
        let pointsPerUnit = viewport.pointsPerMile / units.distance(1).value
        let distance = [1.0, 2, 5, 10, 20, 50].first { $0 * pointsPerUnit > 52 } ?? 100
        return stride(from: distance, to: viewport.radius / pointsPerUnit, by: distance).map { value in
            (value * pointsPerUnit, String(Int(value)))
        }
    }

    /// Returns a scale around the screen with a mark every ten degrees. Each one points to the antenna.
    private static func bearingMarks(in viewport: ScopeViewport) -> [LineDrawing.Element] {
        stride(from: 0, to: 360, by: 10).flatMap { direction in
            let distance = viewport.distanceToEdge(toward: direction)
            let length = direction.truncatingRemainder(dividingBy: 30) == 0 ? 7.0 : 3.6
            return [LineDrawing.Element].line(
                from: viewport.point(toward: direction, distance: distance),
                to: viewport.point(toward: direction, distance: distance - length)
            )
        }
    }
}

extension Atlas {
    /// Returns the name of the closest town that can be written with the stroke font. The map has more towns than the atlas.
    func placeName(at location: Coordinate, _ map: BaseMap?) -> String? {
        let towns = map?.towns.map { ($0.name, $0.coordinate) } ?? []
        let city = city(near: location).map { ($0.name, $0.coordinate) }
        return (towns + [city].compactMap(\.self)).filter { StrokeFont.supported($0.0) != nil }
            .min { location.distance(to: $0.1) < location.distance(to: $1.1) }?.0
    }
}
