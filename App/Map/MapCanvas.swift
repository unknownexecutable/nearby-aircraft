import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import Synchronization

/// Draws the map with the moving aircraft, and moves it with the fingers.
struct MapCanvas: View {
    let model: MapModel
    let clock: CoreClock
    /// Whether something else is in front of the whole map. iOS would go on drawing it.
    let isCovered: Bool
    let onOpen: (Atlas.Airport) -> Void
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var renderer = MapRenderer()

    var body: some View {
        TimelineView(.animation(minimumInterval: model.frameInterval, paused: model.isStill || isCovered)) { timeline in
            let snapshot = model.snapshot(at: clock.timestamp(of: timeline.date))
            Canvas(rendersAsynchronously: true) { @Sendable [renderer] context, _ in
                renderer.draw(snapshot, in: context)
            }
        }
        .font(.system(size: MapFrame.symbolSize))
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            model.resize(to: $0)
        }
        .contentShape(.rect)
        .gesture(MapPanGesture(onTouch: model.stop, onChange: model.pan, onEnd: model.endPan))
        .gesture(MapPinchGesture(onChange: model.zoom))
        .gesture(
            SpatialTapGesture(count: 2).onEnded { tap in
                model.zoomIn(at: tap.location, isAnimated: !reducesMotion)
            }.exclusively(
                before: SpatialTapGesture().onEnded { tap in
                    if let airport = model.select(at: tap.location) { onOpen(airport) }
                }
            )
        )
        .foregroundTask { await model.run() }
    }
}

/// Draws the frames of the map. SwiftUI does that on different threads.
private final class MapRenderer: Sendable {
    /// What is kept from one frame to the next.
    private struct State {
        var background = CachedPaths<MapBackground> { MapPaths($0) }
        var baseMap = CachedPaths<BaseMap> { MapPaths($0) }
        /// `nil` until a character has been measured.
        var labelLayout: LabelLayout?
    }

    private let state = Mutex(State())

    private static let world = MapPaths(MapBackground.world)
    private static let font = Font.system(size: 11, design: .monospaced)
    private static let maximumNameCount = 60
    /// On a map of a larger area, only the selected aircraft has a name.
    private static let maximumMilesPerPointWithNames = 1.0

    func draw(_ snapshot: MapSnapshot, in context: GraphicsContext) {
        let viewport = snapshot.viewport
        let (background, baseMap) = state.withLock { state in
            (
                snapshot.background == .world ? Self.world : state.background.paths(of: snapshot.background),
                snapshot.baseMap.map { state.baseMap.paths(of: $0) }
            )
        }
        background.draw(in: context, viewport, with: baseMap, .evening)

        var trail = Path()
        trail.addLines(snapshot.trail.map(viewport.point))
        context.stroke(trail, with: .color(Color(.flash)), lineWidth: 1.5)

        let places = snapshot.places
        for airport in places where airport.airport != nil {
            let dot = CGRect(x: airport.position.x - 2, y: airport.position.y - 2, width: 4, height: 4)
            context.fill(Path(ellipseIn: dot), with: .style(.secondary))
        }

        let frame = snapshot.frame
        frame?.draw(in: context, highlighted: Set([snapshot.selection].compactMap(\.self)), .evening)

        for label in labels(for: places, frame?.symbols ?? [], selection: snapshot.selection, viewport, context) {
            context.draw(Text(verbatim: label.text).font(Self.font), at: label.frame.origin, anchor: .topLeading)
        }
    }

    private func labels(
        for places: [MapPlace],
        _ symbols: [MapFrame.Symbol],
        selection: AircraftAddress?,
        _ viewport: MapViewport,
        _ context: GraphicsContext
    ) -> [LabelLayout.Label] {
        let hasAircraftNames = viewport.milesPerPoint < Self.maximumMilesPerPointWithNames
        // The most important aircraft are last.
        let aircraft = symbols.reversed().compactMap { symbol -> LabelLayout.Item? in
            if symbol.id == selection { return LabelLayout.Item(symbol, priority: 2) }
            return hasAircraftNames ? LabelLayout.Item(symbol, priority: 1) : nil
        }
        let airports = places.filter { $0.airport != nil }
        return state.withLock { state in
            var layout = state.labelLayout ?? Self.labelLayout(in: context)
            defer { state.labelLayout = layout }
            return layout.place(
                aircraft + places.map { LabelLayout.Item($0, priority: 0) },
                around: symbols.map(\.position) + airports.map(\.position),
                in: viewport.size,
                limit: Self.maximumNameCount
            )
        }
    }

    private static func labelLayout(in context: GraphicsContext) -> LabelLayout {
        // All characters of the font have the same size.
        let size = context.resolve(Text(verbatim: "0").font(font)).measure(in: CGSize(width: 100, height: 100))
        return LabelLayout(characterSize: size, symbolSize: MapFrame.symbolSize)
    }
}

/// Creates the paths only when the contents of the map have changed.
private struct CachedPaths<Contents: Equatable & Sendable>: Sendable {
    private let makePaths: @Sendable (Contents) -> MapPaths
    private var last: (contents: Contents, paths: MapPaths)?

    init(_ makePaths: @escaping @Sendable (Contents) -> MapPaths) { self.makePaths = makePaths }

    mutating func paths(of contents: Contents) -> MapPaths {
        // Two arrays with the same storage are equal without a look at their elements.
        if let last, last.contents == contents { return last.paths }
        let paths = makePaths(contents)
        last = (contents, paths)
        return paths
    }
}
