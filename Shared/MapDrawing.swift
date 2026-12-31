import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

// The app draws every frame of its map with these, and the widget its pictures.

/// The lines of the map as paths. They are created once and then only moved and scaled.
struct MapPaths: Sendable {
    private let projection: MercatorProjection
    private var shores = Path()
    private var borders = Path()
    private var disputedBorders = Path()
    private var roads = Path()
    private var runways = Path()
    /// Where the shores of a base map take the place of less detailed ones.
    private var shoreArea: Path?

    init(_ background: MapBackground) {
        projection = background.projection
        for line in background.lines {
            switch line.kind {
            case .coast, .lakeShore: shores.addLine(line.points)
            case .countryBorder where line.isDisputed: disputedBorders.addLine(line.points)
            case .countryBorder, .stateBorder: borders.addLine(line.points)
            case .runway: runways.addLine(line.points)
            }
        }
    }

    init(_ baseMap: BaseMap) {
        projection = MercatorProjection(center: baseMap.center)
        for line in (baseMap.shores ?? []) + (baseMap.lakes ?? []) { shores.addLine(line.map(projection.point)) }
        for line in baseMap.roads ?? [] { roads.addLine(line.map(projection.point)) }
        shoreArea = baseMap.shoreCorners.map { [projection] southWest, northEast in
            let (a, b) = (projection.point(of: southWest), projection.point(of: northEast))
            return Path(CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y))
        }
    }

    /// - Parameter baseMap: Is drawn on top.
    func draw(in context: GraphicsContext, _ viewport: MapViewport, with baseMap: MapPaths? = nil) {
        var shoreContext = context
        if let baseMap, let area = baseMap.shoreArea {
            let transform = CGAffineTransform(viewport.placement(of: baseMap.projection))
            shoreContext.clip(to: area.applying(transform), options: .inverse)
        }
        for placement in viewport.placements(of: projection) {
            draw(in: context, shoreContext, placement)
        }
        baseMap?.draw(in: context, viewport)
    }

    private func draw(
        in context: GraphicsContext,
        _ shoreContext: GraphicsContext,
        _ placement: MapViewport.Placement
    ) {
        var (context, shoreContext) = (context, shoreContext)
        context.concatenate(CGAffineTransform(placement))
        shoreContext.concatenate(CGAffineTransform(placement))
        // A point on the screen.
        let unit = 1 / placement.scale
        let dashes = StrokeStyle(lineWidth: unit, dash: [4 * unit, 3 * unit])
        context.stroke(borders, with: .style(.quaternary), lineWidth: unit)
        context.stroke(disputedBorders, with: .style(.quaternary), style: dashes)
        context.stroke(roads, with: .style(.tertiary), lineWidth: unit)
        shoreContext.stroke(shores, with: .style(.secondary), lineWidth: unit)
        context.stroke(runways, with: .style(.primary), lineWidth: 2 * unit)
    }
}

extension CGAffineTransform {
    /// In the projection, y points to the north.
    fileprivate init(_ placement: MapViewport.Placement) {
        self.init(
            a: placement.scale,
            b: 0,
            c: 0,
            d: -placement.scale,
            tx: placement.origin.x,
            ty: placement.origin.y
        )
    }
}

extension Path {
    fileprivate mutating func addLine(_ points: [LocalPoint]) { addLines(points.map { CGPoint(x: $0.x, y: $0.y) }) }
}

extension MapFrame {
    /// The size of the font for the symbols. A canvas has to set it, or they would grow with the text size of the user.
    static let symbolSize = 16.0

    func draw(in context: GraphicsContext, highlighted: Set<AircraftAddress>) {
        var symbol = context.resolve(Image(systemName: "airplane"))
        symbol.shading = .style(.primary)
        var highlightedSymbol = symbol
        highlightedSymbol.shading = .color(Color(.highlight))
        for aircraft in symbols {
            var context = context
            context.translateBy(x: aircraft.position.x, y: aircraft.position.y)
            // The symbol points to the right.
            context.rotate(by: .degrees(aircraft.heading - 90))
            context.draw(highlighted.contains(aircraft.id) ? highlightedSymbol : symbol, at: .zero)
        }
    }
}
