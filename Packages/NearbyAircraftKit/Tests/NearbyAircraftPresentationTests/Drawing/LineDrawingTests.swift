import Foundation
import Testing

@testable import NearbyAircraftPresentation

@Suite("Line drawing")
struct LineDrawingTests {
    /// Returns a point of a curve, from 0 at its start to 1 at its end.
    private func point(of curve: LineDrawing.Element, from start: CGPoint, at t: Double) -> CGPoint? {
        guard case .curve(let end, let control1, let control2) = curve else { return nil }
        let weights = [pow(1 - t, 3), 3 * pow(1 - t, 2) * t, 3 * (1 - t) * t * t, t * t * t]
        let points = [start, control1, control2, end]
        return CGPoint(
            x: zip(weights, points).reduce(0) { $0 + $1.0 * $1.1.x },
            y: zip(weights, points).reduce(0) { $0 + $1.0 * $1.1.y }
        )
    }

    /// The contrast to the background as the Web Content Accessibility Guidelines define it.
    private func contrast(of color: LineDrawing.Color) -> Double {
        func luminance(_ color: LineDrawing.Color) -> Double {
            let components = color.components
            let light = [components.x, components.y, components.z].map { value in
                value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2]
        }
        return (luminance(color) + 0.05) / (luminance(.background) + 0.05)
    }

    @Test("has colors that everybody can read on the background, and only one of them is red")
    func hasReadableColors() {
        for color in LineDrawing.Color.allCases where ![.background, .water].contains(color) {
            #expect(contrast(of: color) >= 4.5, "\(color)")
            let components = color.components
            #expect((components.x > 1.5 * components.y) == (color == .highlight), "\(color)")
        }
        #expect(contrast(of: .ink) > contrast(of: .dimmedInk))
    }

    @Test("draws a circle that is round")
    func drawsCircle() throws {
        let elements = [LineDrawing.Element].circle(around: CGPoint(x: 5, y: 5), radius: 100)
        var start = CGPoint(x: 105, y: 5)
        #expect(elements.first == .move(start))
        for element in elements.dropFirst().dropLast() {
            for t in stride(from: 0, through: 1, by: 0.1) {
                let position = try #require(point(of: element, from: start, at: t))
                #expect(abs(hypot(position.x - 5, position.y - 5) - 100) < 0.1)
            }
            start = try #require(element.end)
        }
    }

    @Test("rounds the corners of a line, but keeps its ends")
    func smoothsLine() {
        let corner = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)]
        let line = [LineDrawing.Element].smoothLine(through: corner)
        #expect(line.first == .move(corner[0]))
        #expect(line.last == .line(corner[2]))
        #expect(line.count == 3)
        #expect(point(of: line[1], from: corner[0], at: 1) == CGPoint(x: 10, y: 5))

        let ring = [LineDrawing.Element].smoothLine(through: corner + [corner[0]])
        #expect(ring.count == 5)
        #expect(ring.last == .close)
        #expect([LineDrawing.Element].smoothLine(through: [corner[0]]).isEmpty)
        #expect(
            [LineDrawing.Element].smoothLine(through: Array(corner.prefix(2))) == .line(from: corner[0], to: corner[1])
        )
    }

    @Test("puts a dark rim behind a text, and aligns it")
    func writesText() throws {
        let font = StrokeFont(height: 8, lineWidth: 1)
        var drawing = LineDrawing()
        drawing.write("LAX", at: CGPoint(x: 50, y: 0), in: font, .ink, alignment: .trailing, haloWidth: 3)
        #expect(drawing.shapes.map(\.color) == [.background, .ink])
        #expect(drawing.shapes.map(\.style) == [.line(width: 4), .line(width: 1)])
        #expect(
            drawing.shapes[1].elements == font.elements(of: "LAX", at: CGPoint(x: 50 - font.width(of: "LAX"), y: 0))
        )
        // An empty text is no shape.
        drawing.write("", at: .zero, in: font, .ink)
        #expect(drawing.shapes.count == 2)
    }
}
