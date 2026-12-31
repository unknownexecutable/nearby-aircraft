import Foundation
import NearbyAircraftCore
import Testing

@testable import NearbyAircraftPresentation

@Suite("Engraving")
struct EngravingTests {
    private static let types: [ShortCode] = ["B744", "B738", "C172", "C130", "H60", "V22", "B2", "BALL", "GLID", "DR1"]

    private func silhouette(_ code: ShortCode) throws -> [LineDrawing.Element] {
        Silhouette(of: try #require(Atlas.bundled.aircraftType(code))).elements(around: .zero, size: 168)
    }

    /// The width of the first area of a line between two points.
    private func width(of line: Engraving.Line, at x: Double) -> Double {
        let points = line.elements.compactMap(\.end).filter { abs($0.x - x) < 1.3 }
        return (points.map(\.y).max() ?? 0) - (points.map(\.y).min() ?? 0)
    }

    @Test("has lines all over the aircraft, and none beside it", arguments: types)
    func coversAircraft(code: ShortCode) throws {
        let silhouette = try silhouette(code)
        let engraving = Engraving(of: silhouette)
        let (outer, inner) = (silhouette.compactMap(\.end), engraving.lines.flatMap(\.elements).compactMap(\.end))
        #expect(engraving.lines.count > 10)
        #expect(!engraving.outline.isEmpty)
        for coordinate in [\CGPoint.x, \.y] {
            let (outerValues, innerValues) = (
                outer.map { $0[keyPath: coordinate] }, inner.map { $0[keyPath: coordinate] }
            )
            let (low, high) = (try #require(outerValues.min()), try #require(outerValues.max()))
            #expect(try #require(innerValues.min()) > low - 2 && #require(innerValues.max()) < high + 2)
            #expect(try #require(innerValues.max()) - #require(innerValues.min()) > 0.85 * (high - low))
        }
    }

    @Test("makes the fuselage look round, with the light from the left")
    func shadesFuselage() throws {
        let line = try #require(Engraving(of: silhouette("B738")).lines.first { $0.y > -60 })
        let (left, right) = (width(of: line, at: -4), width(of: line, at: 8))
        #expect(left > 2 * right)
        #expect(right > 0)
    }

    @Test("hides the wing below the fuselage, and the fuselage below a high wing")
    func hidesLowerParts() {
        func square(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> [LineDrawing.Element] {
            .rectangle(
                CGRect(
                    x: x.lowerBound,
                    y: y.lowerBound,
                    width: x.upperBound - x.lowerBound,
                    height: y.upperBound - y.lowerBound
                )
            )
        }
        let (wing, fuselage) = (square(-50...50, -10...10), square(-5...5, -60...60))
        func points(_ parts: [LineDrawing.Element]) -> [CGPoint] { Engraving(of: parts).outline.compactMap(\.end) }
        func isHidden(_ points: [CGPoint], _ x: ClosedRange<Double>, _ y: Double) -> Bool {
            // The line of a visible edge goes on until the corner.
            !points.contains { $0.x > x.lowerBound && $0.x < x.upperBound && abs($0.y - y) < 0.1 }
        }
        let low = Engraving(of: wing + fuselage).outline
        let high = Engraving(of: fuselage + wing).outline
        #expect(low.count > high.count - 1)
        #expect(low.contains { $0.end.map { abs(abs($0.x) - 5) < 1.3 && abs(abs($0.y) - 10) < 0.1 } ?? false })
        #expect(high.contains { $0.end.map { abs(abs($0.x) - 5) < 0.1 && abs(abs($0.y) - 10) < 1.3 } ?? false })
        #expect(isHidden(points(wing + fuselage), -3.5...3.5, 10))
    }

    @Test("does not need an aircraft")
    func acceptsNothing() {
        #expect(Engraving(of: []).lines.isEmpty)
        #expect(Engraving(of: []).outline.isEmpty)
    }
}
