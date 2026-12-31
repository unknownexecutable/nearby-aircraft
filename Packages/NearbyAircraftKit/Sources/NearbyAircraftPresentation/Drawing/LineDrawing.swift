import Foundation

#if canImport(Darwin)
// On Apple's systems, it contains the functions of rectangles. One import is enough for the whole module.
import CoreGraphics
#endif

/// A picture made of lines and areas, as a vector display shows it.
///
/// The app only has to copy it to the screen, so that the tests can check what the user sees.
public struct LineDrawing: Sendable, Equatable {
    public enum Element: Sendable, Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, control1: CGPoint, control2: CGPoint)
        case close
    }

    public enum Color: Sendable, Hashable, CaseIterable {
        case ink
        case dimmedInk
        /// The glow of the phosphor.
        case phosphor
        /// The phosphor where the beam meets it.
        case flash
        /// A color of ``EveningSky``, from 0 at the horizon to 1 at the zenith.
        case evening(Double)
        /// Only for areas. It is too dark for lines and texts.
        case water
        /// Only for the closest aircraft.
        case highlight
        case background

        /// The evening sky has many more colors between these.
        public static var allCases: [Self] {
            [.ink, .dimmedInk, .phosphor, .flash, .water, .highlight, .background]
                + stride(from: 0, through: 1, by: 0.125).map(evening)
        }

        /// Red, green and blue in sRGB, from 0 to 1.
        public var components: SIMD3<Double> {
            let hexadecimal: SIMD3<Double> =
                switch self {
                case .ink: SIMD3(0xF2, 0xEF, 0xE6)
                case .dimmedInk: SIMD3(0xAB, 0xA7, 0x9C)
                case .phosphor: SIMD3(0xE2, 0xDC, 0xCE)
                case .flash: SIMD3(0xB8, 0xE3, 0xFF)
                case .evening(let position): 255 * EveningSky.color(at: position)
                case .water: SIMD3(0x0F, 0x3D, 0x70)
                case .highlight: SIMD3(0xF2, 0x3A, 0x4E)
                case .background: SIMD3(0x05, 0x05, 0x06)
                }
            return hexadecimal / 255
        }
    }

    public enum Style: Sendable, Equatable {
        case line(width: Double, isRounded: Bool = true)
        case dashedLine
        /// An area in another one is a hole.
        case area
        /// Areas that overlap each other are one area.
        case silhouette
    }

    public struct Shape: Sendable, Equatable {
        public let elements: [Element]
        public let style: Style
        public let color: Color
        public let opacity: Double
    }

    public enum Alignment: Sendable {
        case leading
        case center
        case trailing
    }

    /// The first ones are at the bottom.
    public private(set) var shapes: [Shape] = []

    public init() {}

    mutating func add(_ elements: [Element], _ style: Style, _ color: Color, opacity: Double = 1) {
        guard !elements.isEmpty else { return }
        shapes.append(Shape(elements: elements, style: style, color: color, opacity: opacity))
    }

    /// Adds another drawing, whose origin comes to a point in this one.
    mutating func add(_ other: LineDrawing, rotatedBy angle: Double = 0, around center: CGPoint) {
        let (dx, dy) = (cos(angle * .pi / 180), sin(angle * .pi / 180))
        for shape in other.shapes {
            let elements = shape.elements.map { element in
                element.mapPoints { CGPoint(x: center.x + $0.x * dx - $0.y * dy, y: center.y + $0.x * dy + $0.y * dx) }
            }
            add(elements, shape.style, shape.color, opacity: shape.opacity)
        }
    }

    /// Returns the drawing with a dark border around everything, so that it is visible in front of a bright picture.
    func withShadow(width: Double) -> LineDrawing {
        var result = LineDrawing()
        for shape in shapes where shape.color != .background {
            let lineWidth =
                switch shape.style {
                case .line(let lineWidth, _): lineWidth
                case .dashedLine, .area, .silhouette: 0.0
                }
            result.add(shape.elements, .line(width: lineWidth + width), .background, opacity: 0.6 * shape.opacity)
        }
        result.shapes += shapes
        return result
    }

    /// - Parameters:
    ///   - position: The upper edge of the text, and its left edge, center or right edge.
    ///   - haloWidth: Of the dark rim that separates the text from what is beneath it.
    ///   - maximumWidth: A longer text gets narrower letters.
    mutating func write(
        _ text: String,
        at position: CGPoint,
        in font: StrokeFont,
        _ color: Color,
        opacity: Double = 1,
        alignment: Alignment = .leading,
        haloWidth: Double = 0,
        maximumWidth: Double = .infinity
    ) {
        let font = font.fitting(text, into: maximumWidth)
        let width = font.width(of: text)
        let offset: Double =
            switch alignment {
            case .leading: 0
            case .center: width / 2
            case .trailing: width
            }
        let elements = font.elements(of: text, at: CGPoint(x: position.x - offset, y: position.y))
        if haloWidth > 0 {
            add(elements, .line(width: font.lineWidth + haloWidth), .background, opacity: 0.8)
        }
        add(elements, .line(width: font.lineWidth), color, opacity: opacity)
    }
}

extension LineDrawing.Element {
    func mapPoints(_ transform: (CGPoint) -> CGPoint) -> Self {
        switch self {
        case .move(let point): .move(transform(point))
        case .line(let point): .line(transform(point))
        case .curve(let end, let control1, let control2):
            .curve(transform(end), control1: transform(control1), control2: transform(control2))
        case .close: .close
        }
    }
}

extension [LineDrawing.Element] {
    static func line(from start: CGPoint, to end: CGPoint) -> Self { [.move(start), .line(end)] }

    static func circle(around center: CGPoint, radius: Double) -> Self {
        // Four curves are a circle to within a thousandth of its radius.
        let handle = radius * 0.5523
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: center.x + x, y: center.y + y) }
        return [
            .move(point(radius, 0)),
            .curve(point(0, radius), control1: point(radius, handle), control2: point(handle, radius)),
            .curve(point(-radius, 0), control1: point(-handle, radius), control2: point(-radius, handle)),
            .curve(point(0, -radius), control1: point(-radius, -handle), control2: point(-handle, -radius)),
            .curve(point(radius, 0), control1: point(handle, -radius), control2: point(radius, -handle)),
            .close,
        ]
    }

    static func rectangle(_ rect: CGRect) -> Self {
        [
            .move(CGPoint(x: rect.minX, y: rect.minY)), .line(CGPoint(x: rect.maxX, y: rect.minY)),
            .line(CGPoint(x: rect.maxX, y: rect.maxY)), .line(CGPoint(x: rect.minX, y: rect.maxY)), .close,
        ]
    }

    /// The corners of a rectangle without its sides.
    static func corners(of rect: CGRect, length: Double) -> Self {
        func corner(_ x: Double, _ y: Double, right: Double, down: Double) -> Self {
            [
                .move(CGPoint(x: x, y: y + down * length)), .line(CGPoint(x: x, y: y)),
                .line(CGPoint(x: x + right * length, y: y)),
            ]
        }
        return corner(rect.minX, rect.minY, right: 1, down: 1) + corner(rect.maxX, rect.minY, right: -1, down: 1)
            + corner(rect.maxX, rect.maxY, right: -1, down: -1) + corner(rect.minX, rect.maxY, right: 1, down: -1)
    }

    static func roundedRectangle(_ rect: CGRect, radius: Double) -> Self {
        func corner(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        let (left, right, top, bottom) = (rect.minX, rect.maxX, rect.minY, rect.maxY)
        return [
            .move(corner(left + radius, top)),
            .line(corner(right - radius, top)),
            .curve(corner(right, top + radius), control1: corner(right, top), control2: corner(right, top)),
            .line(corner(right, bottom - radius)),
            .curve(corner(right - radius, bottom), control1: corner(right, bottom), control2: corner(right, bottom)),
            .line(corner(left + radius, bottom)),
            .curve(corner(left, bottom - radius), control1: corner(left, bottom), control2: corner(left, bottom)),
            .line(corner(left, top + radius)),
            .curve(corner(left + radius, top), control1: corner(left, top), control2: corner(left, top)),
            .close,
        ]
    }

    /// Connects the middles of the sides with curves, because a shore has no corners at this scale.
    static func smoothLine(through points: [CGPoint]) -> Self {
        guard points.count > 2, let first = points.first, let last = points.last else {
            return points.count == 2 ? line(from: points[0], to: points[1]) : []
        }
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        // A curve with one control point as one with two.
        func curve(from start: CGPoint, to end: CGPoint, control: CGPoint) -> Element {
            func handle(_ point: CGPoint) -> CGPoint {
                CGPoint(x: point.x + (control.x - point.x) * 2 / 3, y: point.y + (control.y - point.y) * 2 / 3)
            }
            return .curve(end, control1: handle(start), control2: handle(end))
        }
        let isClosed = first == last
        let corners = isClosed ? [CGPoint](points.dropLast()) : points
        var position = isClosed ? middle(corners[corners.count - 1], corners[0]) : first
        var elements: Self = [.move(position)]
        for index in isClosed ? 0..<corners.count : 1..<(corners.count - 1) {
            let end = middle(corners[index], corners[(index + 1) % corners.count])
            elements.append(curve(from: position, to: end, control: corners[index]))
            position = end
        }
        elements.append(isClosed ? .close : .line(last))
        return elements
    }
}
