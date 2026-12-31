import Foundation
import NearbyAircraftCore

/// An aircraft as on a banknote. Its lines are wide where the light falls on it, so its parts look round.
struct Engraving {
    struct Line {
        let y: Double
        /// Areas, because the width of the line changes.
        let elements: [LineDrawing.Element]
    }

    /// From the top to the bottom.
    let lines: [Line]
    /// What is visible of the outlines. Parts cover each other.
    let outline: [LineDrawing.Element]

    /// - Parameters:
    ///   - silhouette: The closed outlines of the parts. The last one is on top.
    ///   - spacing: Between two lines.
    init(of silhouette: [LineDrawing.Element], spacing: Double = 2.2) {
        let parts = Part.all(in: silhouette)
        let (top, bottom) = (parts.map(\.top).min() ?? 0, parts.map(\.bottom).max() ?? 0)
        lines = stride(from: top + spacing / 2, to: bottom, by: spacing).map { y in
            var covered: [ClosedRange<Double>] = []
            var elements: [LineDrawing.Element] = []
            for part in parts.reversed() {
                let spans = part.spans(at: y)
                for span in spans {
                    for piece in span.subtracting(covered) {
                        elements += Self.band(piece, at: y) { spacing * (0.16 + 0.6 * part.light(at: $0, y, in: span)) }
                    }
                }
                covered += spans
            }
            return Line(y: y, elements: elements)
        }
        outline = parts.indices.flatMap { parts[$0].outline(below: parts[($0 + 1)...]) }
    }

    /// - Parameter width: At a point of the line.
    private static func band(
        _ piece: ClosedRange<Double>,
        at y: Double,
        width: (Double) -> Double
    ) -> [LineDrawing.Element] {
        let length = piece.upperBound - piece.lowerBound
        let count = max(1, Int((length / 2.5).rounded(.up)))
        let points = (0...count).map { index in
            let x = piece.lowerBound + length * Double(index) / Double(count)
            return (x: x, half: width(x) / 2)
        }
        let corners =
            points.map { CGPoint(x: $0.x, y: y - $0.half) } + points.reversed().map { CGPoint(x: $0.x, y: y + $0.half) }
        return [.move(corners[0])] + corners.dropFirst().map { .line($0) } + [.close]
    }
}

/// A part of an aircraft with straight edges.
private struct Part {
    private let corners: [SIMD2<Double>]
    /// The upper left and the lower right end.
    private let minimum: SIMD2<Double>
    private let maximum: SIMD2<Double>

    var top: Double { minimum.y }
    var bottom: Double { maximum.y }

    private init(_ corners: [SIMD2<Double>]) {
        self.corners = corners
        minimum = corners.dropFirst().reduce(corners[0]) { pointwiseMin($0, $1) }
        maximum = corners.dropFirst().reduce(corners[0]) { pointwiseMax($0, $1) }
    }

    static func all(in silhouette: [LineDrawing.Element]) -> [Part] {
        var parts: [[SIMD2<Double>]] = []
        for element in silhouette {
            switch element {
            case .move(let point): parts.append([SIMD2(point)])
            case .line(let point): parts[parts.count - 1].append(SIMD2(point))
            case .curve(let end, let control1, let control2):
                guard let start = parts.last?.last else { continue }
                parts[parts.count - 1] += (1...10).map { index in
                    let part = Double(index) / 10
                    // Three straight lines, then two, then one.
                    let (a, b) = (
                        start.mixed(with: SIMD2(control1), part), SIMD2(control1).mixed(with: SIMD2(control2), part)
                    )
                    let c = SIMD2(control2).mixed(with: SIMD2(end), part)
                    return a.mixed(with: b, part).mixed(with: b.mixed(with: c, part), part)
                }
            case .close: break
            }
        }
        return parts.filter { $0.count > 2 }.map(Part.init)
    }

    private func edge(_ index: Int) -> (start: SIMD2<Double>, end: SIMD2<Double>) {
        (corners[index], corners[index + 1 == corners.count ? 0 : index + 1])
    }

    /// Returns where a level line is inside of the part.
    func spans(at y: Double) -> [ClosedRange<Double>] {
        guard y > top, y < bottom else { return [] }
        var crossings: [Double] = []
        for index in corners.indices {
            let (start, end) = edge(index)
            if (start.y <= y) != (end.y <= y) {
                crossings.append(start.x + (y - start.y) / (end.y - start.y) * (end.x - start.x))
            }
        }
        crossings.sort()
        return stride(from: 1, to: crossings.count, by: 2).map { crossings[$0 - 1]...crossings[$0] }
    }

    private func contains(_ point: SIMD2<Double>) -> Bool {
        guard point.x > minimum.x, point.x < maximum.x else { return false }
        return spans(at: point.y).contains { $0.contains(point.x) }
    }

    /// Returns how much light falls on a point, from 0 to 1. It comes from the upper left.
    func light(at x: Double, _ y: Double, in span: ClosedRange<Double>) -> Double {
        let size = maximum - minimum
        if size.y >= size.x {
            // A fuselage or an engine is a tube.
            let half = max(0.01, (span.upperBound - span.lowerBound) / 2)
            let side = ((x - span.lowerBound) / half - 1).clamped(to: -1...1)
            return max(0.06, cos(asin(side) + 0.55))
        }
        // The upper side of a wing is bent, and its front edge is the brightest.
        var (front, back) = (Double.infinity, -Double.infinity)
        for index in corners.indices {
            let (start, end) = edge(index)
            if (start.x <= x) != (end.x <= x) {
                let height = start.y + (x - start.x) / (end.x - start.x) * (end.y - start.y)
                (front, back) = (min(front, height), max(back, height))
            }
        }
        guard back > front else { return 0.5 }
        let depth = ((y - front) / (back - front)).clamped(to: 0...1)
        return (0.95 - 0.65 * depth) * (x < (minimum.x + maximum.x) / 2 ? 1 : 0.78)
    }

    /// Returns what is visible of the outline.
    func outline(below others: ArraySlice<Part>) -> [LineDrawing.Element] {
        var elements: [LineDrawing.Element] = []
        var isVisible = false
        for index in corners.indices {
            let (start, end) = edge(index)
            let distance = end - start
            let count = max(1, Int((hypot(distance.x, distance.y) / 1.2).rounded(.up)))
            func point(_ step: Double) -> SIMD2<Double> { start.mixed(with: end, step / Double(count)) }
            for step in 0..<count {
                let wasVisible = isVisible
                isVisible = !others.contains { $0.contains(point(Double(step) + 0.5)) }
                if isVisible, !wasVisible { elements.append(.move(CGPoint(point(Double(step))))) }
                if wasVisible, !isVisible { elements.append(.line(CGPoint(point(Double(step))))) }
            }
            if isVisible { elements.append(.line(CGPoint(end))) }
        }
        return elements
    }
}

extension SIMD2<Double> {
    fileprivate init(_ point: CGPoint) { self.init(x: point.x, y: point.y) }

    /// - Parameter part: From 0 for this point to 1 for the other one.
    fileprivate func mixed(with other: Self, _ part: Double) -> Self { self + part * (other - self) }
}

extension CGPoint {
    fileprivate init(_ point: SIMD2<Double>) { self.init(x: point.x, y: point.y) }
}

extension ClosedRange<Double> {
    /// Returns what remains of the range without others.
    fileprivate func subtracting(_ others: [Self]) -> [Self] {
        others.reduce([self]) { pieces, other in
            pieces.flatMap { piece -> [Self] in
                guard piece.overlaps(other) else { return [piece] }
                var rest: [Self] = []
                if piece.lowerBound < other.lowerBound { rest.append(piece.lowerBound...other.lowerBound) }
                if piece.upperBound > other.upperBound { rest.append(other.upperBound...piece.upperBound) }
                return rest
            }
        }
    }
}

extension LineDrawing {
    /// - Parameter color: At a height, from 0 at the top of the aircraft to 1 at its bottom.
    mutating func engrave(
        _ silhouette: [Element],
        spacing: Double = 2.2,
        lineWidth: Double = 1,
        color: (Double) -> Color
    ) {
        let engraving = Engraving(of: silhouette, spacing: spacing)
        add(silhouette, .silhouette, color(0.5), opacity: 0.14)
        guard let top = engraving.lines.first?.y, let bottom = engraving.lines.last?.y, bottom > top else { return }
        for line in engraving.lines { add(line.elements, .silhouette, color((line.y - top) / (bottom - top))) }
        add(engraving.outline, .line(width: lineWidth), color(0.5))
    }
}
