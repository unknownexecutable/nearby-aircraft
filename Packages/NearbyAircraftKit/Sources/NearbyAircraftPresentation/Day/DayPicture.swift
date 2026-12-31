import Foundation
import NearbyAircraftCore

/// All traffic of a day in one picture, like a photograph of a radar screen with a long exposure. The traffic is a circle.
public struct DayPicture: Sendable {
    /// The words in the picture, in the language of the user. The letters are Latin.
    public struct Texts: Sendable {
        let date: String
        let counts: [(number: String, name: String)]
        let facts: [(name: String, value: String)]

        public init(
            date: String,
            counts: [(number: String, name: String)],
            facts: [(name: String, value: String)]
        ) {
            self.date = date
            self.counts = counts
            self.facts = facts
        }
    }

    public static let size = CGSize(width: 360, height: 600)
    /// In nautical miles. With a smaller radius in the settings, there is hardly any traffic on the picture.
    public static let minimumRadius = 10
    /// The parts of the picture, which are drawn on top of each other. In between, the traffic appears in 24 steps, the oldest
    /// first.
    public let layers: [LineDrawing]

    private static let margin = 18.0
    private static let titleFont = StrokeFont(height: 12, widthScale: 0.95, lineWidth: 1.5)
    private static let numberFont = StrokeFont(height: 19, lineWidth: 1.7)
    private static let textFont = StrokeFont(height: 8.4, lineWidth: 1.1)
    private static let factHeight = 15.0
    private static let exposureCount = 24
    private static let maximumSpecialPathCount = 3

    /// Runs in the background, because there can be thousands of aircraft.
    ///
    /// - Parameter map: `nil` if it is not available.
    init(of traffic: DailyTraffic, _ types: [AircraftType], on map: BaseMap?, _ texts: Texts) async {
        let captionHeight = 20 + 44 + Self.factHeight * Double(texts.facts.count) + Self.margin
        let frame = CGRect(x: 0, y: 0, width: Self.size.width, height: Self.size.height - captionHeight)
        let viewport = ScopeViewport(
            bounds: frame,
            center: CGPoint(x: frame.midX, y: frame.midY),
            range: traffic.area.radius
        )
        let center = traffic.area.center
        let paths = traffic.paths.map { Path($0, in: viewport) }.filter { $0.visibleLength > 0 }
        let city = Atlas.bundled.cities(around: center, radius: viewport.range).lazy
            .compactMap { StrokeFont.supported($0.name) }.first
        layers =
            [Self.map(map, around: center, in: viewport)] + Self.exposures(of: paths, in: viewport)
            + [Self.names(around: center, paths, types, in: viewport), Self.caption(texts, city ?? "", below: frame)]
    }
}

extension DayPicture {
    /// The path of an aircraft on the picture.
    private struct Path {
        let type: ShortCode
        let points: [CGPoint]
        private let altitudes: [Altitude]
        let visibleLength: Double
        /// An aircraft leaves more light where it is slow.
        let light: Double

        init(_ path: RecordedPath, in viewport: ScopeViewport) {
            type = path.type
            points = path.points.map(viewport.point)
            altitudes = path.altitudes
            visibleLength = zip(points, points.dropFirst()).reduce(0) { length, line in
                viewport.contains(line.1) ? length + hypot(line.1.x - line.0.x, line.1.y - line.0.y) : length
            }
            light = min(2, 250 / max(60, path.groundSpeed))
        }

        var elements: [LineDrawing.Element] { [.move(points[0])] + points.dropFirst().map { .line($0) } }

        /// The path in the colors of its heights.
        var parts: [(color: LineDrawing.Color, elements: [LineDrawing.Element])] {
            var parts: [(color: LineDrawing.Color, elements: [LineDrawing.Element])] = []
            for index in points.indices.dropFirst() {
                let color = Self.color(at: altitudes[index - 1])
                if parts.last?.color != color { parts.append((color, [.move(points[index - 1])])) }
                parts[parts.count - 1].elements.append(.line(points[index]))
            }
            return parts
        }

        /// More colors would look the same and be slower to draw.
        private static func color(at altitude: Altitude) -> LineDrawing.Color {
            guard let feet = altitude.feet else { return .height(altitude) }
            return .evening((16 * EveningSky.position(of: feet)).rounded() / 16)
        }
    }

    private static func map(_ map: BaseMap?, around center: Coordinate, in viewport: ScopeViewport) -> LineDrawing {
        var drawing = LineDrawing()
        drawing.add(.rectangle(CGRect(origin: .zero, size: size)), .area, .background)
        let projection = LocalProjection(center: center)
        let shores = ((map?.land ?? []) + (map?.water ?? [])).flatMap { line in
            [LineDrawing.Element].smoothLine(through: line.map { viewport.point(of: projection.point(of: $0)) })
        }
        guard !shores.isEmpty else { return drawing }
        ScopeBackground.addSurface(with: shores, in: viewport, to: &drawing)
        drawing.add(shores, .line(width: 0.7), .flash, opacity: 0.35)
        return drawing
    }

    /// The oldest part of the traffic is first.
    private static func exposures(of paths: [Path], in viewport: ScopeViewport) -> [LineDrawing] {
        let lineWidth = 0.7
        let light = paths.reduce(0) { $0 + $1.light * $1.visibleLength * lineWidth }
        let area = viewport.bounds.width * viewport.bounds.height
        // With more traffic, every aircraft has to leave less light. Otherwise, the picture would become white.
        let brightness = 0.2 * area / max(1, light)
        return (0..<exposureCount).map { index in
            var drawing = LineDrawing()
            for path in paths[(paths.count * index / exposureCount)..<(paths.count * (index + 1) / exposureCount)] {
                let opacity = (brightness * path.light).clamped(to: 0.04...0.55)
                // Round ends would shine twice where two parts meet.
                for part in path.parts {
                    drawing.add(part.elements, .line(width: lineWidth, isRounded: false), part.color, opacity: opacity)
                }
            }
            return drawing
        }
    }

    /// The airports, and the paths of the rarest types with their names.
    private static func names(
        around center: Coordinate,
        _ paths: [Path],
        _ types: [AircraftType],
        in viewport: ScopeViewport
    ) -> LineDrawing {
        var drawing = LineDrawing()
        let atlas = Atlas.bundled
        // The corners of the picture show more than the traffic.
        let runways = atlas.runways(around: center, radius: 1.6 * viewport.range).runways
        ScopeBackground.add(runways, in: viewport, to: &drawing)

        var names = PlaceNameLayout(
            viewport,
            clearance: 10,
            avoiding: [CGRect(x: 0, y: 0, width: viewport.bounds.width, height: 38)]
        )
        // The names of the types find another place more easily.
        names.place(
            atlas.airports(around: center, radius: 1.6 * viewport.range),
            runways,
            on: LocalProjection(center: center)
        )
        let specialTypes = types.filter { type in type.scarcity > .common && paths.contains { $0.type == type.code } }
        for type in specialTypes.prefix(maximumSpecialPathCount) {
            let paths = paths.filter { $0.type == type.code }
            for path in paths { drawing.add(path.elements, .line(width: 1.4), .flash) }
            let points = paths.flatMap(\.points).sorted {
                hypot($0.x - viewport.center.x, $0.y - viewport.center.y)
                    < hypot($1.x - viewport.center.x, $1.y - viewport.center.y)
            }
            // Without details such as the kind of the engine
            let name = type.name.replacing(/\s\([^)]*\)/, with: "")
            names.place(StrokeFont.supported(name) ?? "", besideOneOf: points)
        }
        for name in names.names { name.add(to: &drawing, haloWidth: 5) }
        return drawing
    }

    private static func caption(_ texts: Texts, _ placeName: String, below frame: CGRect) -> LineDrawing {
        var drawing = LineDrawing()
        let (left, right) = (margin, size.width - margin)
        drawing.add(
            .rectangle(CGRect(x: 0, y: frame.maxY, width: size.width, height: size.height - frame.maxY)),
            .area,
            .background
        )
        func write(_ text: String, _ font: StrokeFont, _ color: LineDrawing.Color, x: Double, y: Double) {
            drawing.write(
                StrokeFont.supported(text) ?? "",
                at: CGPoint(x: x, y: y),
                in: font,
                color,
                alignment: x == right ? .trailing : .leading,
                haloWidth: y < frame.maxY ? 5 : 0,
                maximumWidth: 0.7 * (right - left)
            )
        }
        write(placeName, titleFont, .ink, x: left, y: margin)
        write(texts.date, textFont, .ink, x: right, y: margin + 3)
        for (index, count) in texts.counts.enumerated() {
            let x = left + Double(index) * (right - left) / Double(texts.counts.count)
            write(count.number, numberFont, .ink, x: x, y: frame.maxY + 20)
            write(count.name, textFont, .dimmedInk, x: x, y: frame.maxY + 45)
        }
        for (index, fact) in texts.facts.enumerated() {
            let y = frame.maxY + 64 + factHeight * Double(index)
            write(fact.name, textFont, .dimmedInk, x: left, y: y)
            write(fact.value, textFont, .ink, x: right, y: y)
        }
        return drawing
    }
}
