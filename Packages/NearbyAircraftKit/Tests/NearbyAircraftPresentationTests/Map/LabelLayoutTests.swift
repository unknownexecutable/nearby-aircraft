import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Label layout")
struct LabelLayoutTests {
    private let size = CGSize(width: 400, height: 800)
    private var layout = LabelLayout(characterSize: CGSize(width: 6, height: 12), symbolSize: 16)

    /// Returns aircraft with the names `UAL100`, `UAL101` and so on.
    private func items(_ points: [CGPoint], priority: Int = 0) -> [LabelLayout.Item] {
        points.enumerated().map { index, point in
            let report = PositionReport.test(AircraftAddress(rawValue: UInt32(index + 1))) {
                $0.callsign = ShortCode("UAL\(100 + index)")
            }
            let symbol = MapFrame.Symbol(track: Track(report), position: point, heading: 0)
            return LabelLayout.Item(symbol, priority: priority)
        }
    }

    @Test("places many names without any overlap, all of them on the screen")
    mutating func avoidsOverlaps() {
        var random = SeededGenerator(seed: 2)
        let points = (0..<150).map { _ in
            CGPoint(x: .random(in: 0...400, using: &random), y: .random(in: 0...800, using: &random))
        }
        let labels = layout.place(items(points), around: points, in: size, limit: 100)
        #expect(labels.count > 50)
        for (index, label) in labels.enumerated() {
            #expect(CGRect(origin: .zero, size: size).contains(label.frame))
            #expect(!labels[..<index].contains { $0.frame.intersects(label.frame) })
            #expect(!points.contains { label.frame.contains($0) })
        }
    }

    @Test("prefers the highest priority, and then the first items")
    mutating func respectsPriority() {
        let points = (0..<4).map { CGPoint(x: 100, y: 50 + Double($0) * 60) }
        let selected = CGPoint(x: 100, y: 400)
        let selectedItem = items([.zero, .zero, .zero, .zero, selected], priority: 1)[4]
        let labels = layout.place(items(points) + [selectedItem], around: points + [selected], in: size, limit: 3)
        #expect(labels.map(\.text) == ["UAL104", "UAL100", "UAL101"])
    }

    @Test("gives the names of places the room that the aircraft leave")
    mutating func placesNamesOfPlaces() throws {
        let position = CGPoint(x: 200, y: 200)
        let city = MapPlace(name: "Seattle", airport: nil, position: position)
        let aircraft = items([CGPoint(x: 230, y: 200)], priority: 1)
        let labels = layout.place(
            [LabelLayout.Item(city, priority: 0)] + aircraft,
            around: [CGPoint(x: 230, y: 200)],
            in: size,
            limit: 10
        )
        #expect(labels.map(\.id) == [try #require(aircraft.first).id, .place("Seattle")])
        #expect(try #require(labels.last).frame.maxX < position.x)
    }

    @Test("keeps a name on its side while the aircraft moves past others")
    mutating func isStable() throws {
        let obstacle = CGPoint(x: 230, y: 200)
        let first = [obstacle, CGPoint(x: 200, y: 200)]
        let label = try #require(layout.place(items(first), around: first, in: size, limit: 10).last)
        #expect(label.text == "UAL101")
        #expect(label.frame.maxX < 200, "There is no room on the right side.")
        let second = [obstacle, CGPoint(x: 200, y: 260)]
        let laterLabel = try #require(layout.place(items(second), around: second, in: size, limit: 10).last)
        #expect(laterLabel.frame.maxX < 200)
    }
}
