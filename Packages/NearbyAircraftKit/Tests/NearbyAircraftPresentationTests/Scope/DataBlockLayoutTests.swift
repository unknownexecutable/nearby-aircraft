import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Data block layout")
struct DataBlockLayoutTests {
    private let bounds = CGRect(x: 0, y: 0, width: 400, height: 600)
    private var layout = DataBlockLayout()

    private func item(_ number: UInt32, x: Double, y: Double, echoTime: Seconds = 0) -> DataBlockLayout.Item {
        .init(
            id: AircraftAddress(rawValue: number),
            echoTime: Timestamp(seconds: echoTime),
            position: CGPoint(x: x, y: y),
            size: CGSize(width: 60, height: 20)
        )
    }

    private mutating func place(_ items: [DataBlockLayout.Item], names: [CGRect] = []) -> [UInt32: CGRect] {
        let placements = layout.place(items, around: items.map(\.position), obstacles: [], avoiding: names, in: bounds)
        return Dictionary(uniqueKeysWithValues: placements.map { ($0.key.rawValue, $0.value.frame) })
    }

    @Test("puts a text at the upper right of its echo, or somewhere else at the edge of the screen")
    mutating func choosesSide() throws {
        let frames = place([item(1, x: 200, y: 300), item(2, x: 395, y: 5)])
        let (first, second) = (try #require(frames[1]), try #require(frames[2]))
        #expect(first.minX > 200 && first.midY < 300)
        #expect(second.maxX < 395 && second.minY > 5)
        #expect(bounds.contains(second))
    }

    @Test("keeps a text where it is while its aircraft moves and others come and go")
    mutating func isStable() throws {
        let first = try #require(place([item(1, x: 200, y: 300)])[1])
        let second = try #require(place([item(2, x: 240, y: 330), item(1, x: 202, y: 300)])[1])
        #expect(second == first.offsetBy(dx: 2, dy: 0))
    }

    @Test("lets a text come closer again only when the beam meets its aircraft")
    mutating func returnsToEcho() throws {
        // The other aircraft are where the text would be.
        let others = [(-20.0, -14.0), (20, -14), (-20, 14), (20, 14), (0, -20), (0, 20)].enumerated().map {
            index,
            offset in
            item(UInt32(index + 2), x: 200 + offset.0, y: 300 + offset.1)
        }
        let far = try #require(
            layout.place(
                [item(1, x: 200, y: 300)],
                around: others.map(\.position),
                obstacles: [],
                avoiding: [],
                in: bounds
            )[AircraftAddress(rawValue: 1)]?.frame
        )
        #expect(hypot(far.midX - 200, far.midY - 300) > 50)
        #expect(try #require(place([item(1, x: 200, y: 300)])[1]) == far)
        let near = try #require(place([item(1, x: 200, y: 300, echoTime: 4.8)])[1])
        #expect(hypot(near.midX - 200, near.midY - 300) < 50)
    }

    @Test("covers the name of a place only if there is no other room")
    mutating func avoidsNames() throws {
        let name = CGRect(x: 205, y: 270, width: 90, height: 20)
        let frame = try #require(place([item(1, x: 200, y: 300)], names: [name])[1])
        #expect(!frame.intersects(name))
        let everything = [bounds]
        #expect(try #require(place([item(2, x: 200, y: 300)], names: everything)[2]).minX > 200)
    }
}
