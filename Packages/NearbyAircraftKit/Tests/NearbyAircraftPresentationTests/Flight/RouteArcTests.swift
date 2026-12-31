import Foundation
import NearbyAircraftCore
import Testing

@testable import NearbyAircraftPresentation

@Suite("Page of an aircraft")
struct RouteArcTests {
    private let arc = RouteArc(in: CGSize(width: 300, height: 90), margin: 10)

    @Test("leads from the departure over the top to the arrival")
    func followsRoute() {
        let (start, middle, end) = (arc.placement(at: 0), arc.placement(at: 0.5), arc.placement(at: 1))
        #expect(start.position == CGPoint(x: 10, y: 80))
        #expect(end.position == CGPoint(x: 290, y: 80))
        #expect(abs(middle.position.x - 150) < 1e-9)
        #expect(abs(middle.position.y - 10) < 1e-9)
    }

    @Test("turns the aircraft up at first, then level, then down")
    func turnsAircraft() {
        #expect(arc.placement(at: 0.1).angle < -10)
        #expect(abs(arc.placement(at: 0.5).angle) < 1e-9)
        #expect(arc.placement(at: 0.9).angle > 10)
    }

    @Test("stays on the arc if the progress is not known", arguments: [-1, 2, Double.nan, .infinity])
    func survivesUnknownProgress(progress: Double) {
        let position = arc.placement(at: progress).position
        #expect((10...290).contains(position.x) && (10...80).contains(position.y))
    }

    @Test("shows the aircraft in the color of its height, and only the closest one in red")
    func colorsPortrait() throws {
        let type = try #require(Atlas.bundled.aircraftType("B744"))
        func colors(_ portrait: AircraftPortrait) -> Set<LineDrawing.Color> {
            Set(portrait.drawing.shapes.map(\.color))
        }
        #expect(colors(AircraftPortrait(of: type, at: .feet(10_000))) == [.evening(0.25)])
        #expect(colors(AircraftPortrait(of: type, at: .feet(10_000), isClosest: true)) == [.highlight])
    }
}
