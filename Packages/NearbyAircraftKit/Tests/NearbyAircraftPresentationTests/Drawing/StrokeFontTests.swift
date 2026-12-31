import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Stroke font")
struct StrokeFontTests {
    private let font = StrokeFont(height: 10, widthScale: 1, lineWidth: 1)

    private func points(_ elements: [LineDrawing.Element]) -> [CGPoint] {
        elements.flatMap { element -> [CGPoint] in
            switch element {
            case .move(let point), .line(let point): [point]
            case .curve(let end, let control1, let control2): [end, control1, control2]
            case .close: []
            }
        }
    }

    @Test("reads all commands of an outline")
    func readsOutline() {
        let elements = StrokeFont.elements(ofPath: "M1 2H3V4L5 .5C1 1 2 2 -3.5 3ZM0 0")
        #expect(
            elements == [
                .move(CGPoint(x: 1, y: 2)), .line(CGPoint(x: 3, y: 2)), .line(CGPoint(x: 3, y: 4)),
                .line(CGPoint(x: 5, y: 0.5)),
                .curve(CGPoint(x: -3.5, y: 3), control1: CGPoint(x: 1, y: 1), control2: CGPoint(x: 2, y: 2)), .close,
                .move(.zero),
            ]
        )
    }

    @Test("keeps every letter inside of its own width", arguments: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/°.-+&%↑↓")
    func fits(character: Character) {
        let text = String(character)
        let points = points(font.elements(of: text, at: .zero))
        #expect(!points.isEmpty)
        // The tail of the Q is a little longer.
        let (width, height) = (font.width(of: text) + 0.6, 10.6)
        #expect(points.allSatisfy { (-0.1...width).contains($0.x) && (-0.1...height).contains($0.y) })
    }

    @Test("writes a text as wide as it says")
    func measuresText() throws {
        let origin = CGPoint(x: 20, y: 30)
        for font in [font, StrokeFont(height: 8.4, lineWidth: 1.2)] {
            let points = points(font.elements(of: "SWA1207", at: origin))
            let (left, right) = (try #require(points.map(\.x).min()), try #require(points.map(\.x).max()))
            #expect(left >= 20)
            #expect(abs(right - 20 - font.width(of: "SWA1207")) < 0.3)
            #expect(points.allSatisfy { $0.y >= 30 && $0.y <= 30.1 + font.height })
        }
        #expect(font.width(of: "") == 0)
    }

    @Test("supports names with accents, but not in other scripts")
    func checksCharacters() {
        #expect(StrokeFont.supported("São Paulo") == "SAO PAULO")
        #expect(StrokeFont.supported("Coeur d'Alene") == "COEUR DALENE")
        #expect(StrokeFont.supported("Łódź") == "LODZ")
        #expect(StrokeFont.supported("Tromsø") == "TROMSO")
        #expect(StrokeFont.supported("東京") == nil)
    }

    @Test("can write the names of all types")
    func supportsTypes() {
        let types = Atlas.bundled.aircraftTypes.values
        #expect(types.count > 2500)
        #expect(types.filter { StrokeFont.supported($0.name) == nil }.map(\.name) == [])
    }
}
