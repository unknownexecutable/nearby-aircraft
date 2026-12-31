import Foundation
import NearbyAircraftCore

/// Finds room for the names of the towns and airports. The larger a town, the larger is its name.
struct PlaceNameLayout {
    struct Name {
        let text: String
        let font: StrokeFont
        let color: LineDrawing.Color
        let opacity: Double
        let frame: CGRect
    }

    private(set) var names: [Name] = []
    private let viewport: ScopeViewport
    private var grid: OccupancyGrid

    private static let ringFont = StrokeFont(height: 6.6, lineWidth: 0.9)
    private static let largeFont = StrokeFont(height: 10.8, widthScale: 1.05, lineWidth: 1)
    private static let mediumFont = StrokeFont(height: 9, widthScale: 0.92, lineWidth: 0.95)
    private static let smallFont = StrokeFont(height: 8, lineWidth: 0.9)
    private static let maximumTownCount = 9

    /// - Parameter clearance: How far away from the antenna the names are at least.
    init(_ viewport: ScopeViewport, clearance: Double, avoiding frames: [CGRect]) {
        self.viewport = viewport
        grid = OccupancyGrid(CGSize(width: viewport.bounds.maxX, height: viewport.bounds.maxY))
        grid.occupy(CGRect(origin: viewport.center, size: .zero).insetBy(dx: -clearance, dy: -clearance))
        for frame in frames { grid.occupy(frame) }
    }

    mutating func place(_ label: String, onRingWithRadius radius: Double) {
        let position = viewport.point(toward: 135, distance: radius)
        place(label, Self.ringFont, opacity: 1, at: [CGPoint(x: position.x + 3, y: position.y + 2)])
    }

    /// - Parameter towns: The largest ones first.
    mutating func place(_ towns: [BaseMap.Town], on projection: LocalProjection) {
        let count = names.count
        for (rank, town) in towns.enumerated() where names.count - count < Self.maximumTownCount {
            guard let text = StrokeFont.supported(town.name), text.count <= 16 else { continue }
            let font = rank < 2 ? Self.largeFont : rank < 8 ? Self.mediumFont : Self.smallFont
            let position = viewport.point(of: projection.point(of: town.coordinate))
            let origin = CGPoint(x: position.x - font.width(of: text) / 2, y: position.y - font.height / 2)
            place(
                text,
                font,
                opacity: rank < 2 ? 0.85 : 0.7,
                at: [0.0, -12, 12, -24, 24].map { CGPoint(x: origin.x, y: origin.y + $0) }
            )
        }
    }

    /// Writes the codes of the airports beside their runways.
    ///
    /// - Parameter airports: The most important ones first.
    mutating func place(_ airports: [Atlas.Airport], _ runways: [Runway], on projection: LocalProjection) {
        for airport in airports {
            let code = airport.code.string
            let points =
                [viewport.point(of: projection.point(of: airport.coordinate))]
                + runways.filter { $0.name.hasPrefix(code + " ") }.map { viewport.point(of: $0.ends.0) }
            let (xs, ys) = (points.map(\.x), points.map(\.y))
            let (left, right) = ((xs.min() ?? 0) - 6, (xs.max() ?? 0) + 6)
            let (top, bottom) = ((ys.min() ?? 0) - 5, (ys.max() ?? 0) + 5)
            let size = CGSize(width: Self.smallFont.width(of: code), height: Self.smallFont.height)
            place(
                code,
                Self.smallFont,
                opacity: 1,
                at: [
                    CGPoint(x: right, y: (top + bottom - size.height) / 2),
                    CGPoint(x: left - size.width, y: (top + bottom - size.height) / 2),
                    CGPoint(x: (left + right - size.width) / 2, y: bottom),
                    CGPoint(x: (left + right - size.width) / 2, y: top - size.height),
                ]
            )
        }
    }

    /// Writes a text beside one of some points. The first ones are preferred.
    mutating func place(_ text: String, besideOneOf points: [CGPoint]) {
        let (font, gap) = (Self.mediumFont, 7.0)
        let width = font.width(of: text)
        let origins = points.flatMap { point -> [CGPoint] in
            let y = point.y - font.height / 2
            return [CGPoint(x: point.x + gap, y: y), CGPoint(x: point.x - gap - width, y: y)]
        }
        place(text, font, .ink, opacity: 1, at: origins)
    }

    func add(to drawing: inout LineDrawing, haloWidth: Double = 3) {
        for name in names {
            let origin = name.frame.origin
            drawing.write(name.text, at: origin, in: name.font, name.color, opacity: name.opacity, haloWidth: haloWidth)
        }
    }

    /// Writes a text at the first of some places where it covers nothing else.
    private mutating func place(
        _ text: String,
        _ font: StrokeFont,
        _ color: LineDrawing.Color = .dimmedInk,
        opacity: Double,
        at origins: [CGPoint]
    ) {
        let size = CGSize(width: font.width(of: text), height: font.height)
        let frames = origins.map { CGRect(origin: $0, size: size) }
        guard let frame = frames.first(where: { grid.isFree($0.insetBy(dx: -6, dy: -4)) }) else { return }
        grid.occupy(frame.insetBy(dx: -4, dy: -3))
        names.append(Name(text: text, font: font, color: color, opacity: opacity, frame: frame))
    }
}
