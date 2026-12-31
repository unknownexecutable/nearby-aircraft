import Foundation
import NearbyAircraftCore

/// Finds room for the texts next to the echoes of a scope.
///
/// A text stays on the same side of its echo as long as possible. Only when the beam meets the aircraft again, it moves closer
/// if there is room.
struct DataBlockLayout: Sendable {
    struct Item: Sendable {
        let id: AircraftAddress
        let echoTime: Timestamp
        let position: CGPoint
        let size: CGSize
    }

    struct Placement: Sendable {
        let frame: CGRect
        /// The line from the echo to the text.
        let leader: (start: CGPoint, end: CGPoint)
    }

    private struct Side: Hashable {
        /// From the echo to the text on the screen, with a length of about 1.
        let direction: SIMD2<Double>
        /// Of the line to the text.
        let length: Double
    }

    /// The best ones are first.
    private static let allSides = [12.0, 24, 40].flatMap { length in
        [
            SIMD2(0.7, -0.7), SIMD2(0.7, 0.7), SIMD2(-0.7, -0.7), SIMD2(-0.7, 0.7),
            SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, -1), SIMD2(0, 1),
        ].map { Side(direction: $0, length: length) }
    }
    private static let echoSize = 11.0
    private static let spacing = 3.0

    private var lastSides: [AircraftAddress: (side: Side, echoTime: Timestamp)] = [:]

    /// - Parameters:
    ///   - items: The most important ones first. There is not always room for all of them.
    ///   - echoes: What no text may cover, like the obstacles.
    ///   - names: What a text covers only if there is no other room.
    mutating func place(
        _ items: [Item],
        around echoes: [CGPoint],
        obstacles: [CGRect],
        avoiding names: [CGRect],
        in bounds: CGRect
    ) -> [AircraftAddress: Placement] {
        var texts = OccupancyGrid(bounds.size)
        for echo in echoes {
            texts.occupy(
                CGRect(x: echo.x, y: echo.y, width: 0, height: 0).insetBy(
                    dx: -Self.echoSize / 2,
                    dy: -Self.echoSize / 2
                )
            )
        }
        for obstacle in obstacles { texts.occupy(obstacle) }
        var everything = texts
        for name in names { everything.occupy(name) }
        var placements: [AircraftAddress: Placement] = [:]
        var sides: [AircraftAddress: (side: Side, echoTime: Timestamp)] = [:]
        for item in items {
            func isFree(_ side: Side, in grid: OccupancyGrid) -> Bool {
                grid.isFree(Self.frame(of: item, on: side).insetBy(dx: -Self.spacing, dy: -Self.spacing))
            }
            let last = lastSides[item.id]
            let closerSides = last.map { last in
                last.echoTime == item.echoTime ? [] : Self.allSides.filter { $0.length < last.side.length }
            }
            let side =
                closerSides?.first { isFree($0, in: everything) }
                ?? last.flatMap { isFree($0.side, in: texts) ? $0.side : nil }
                ?? Self.allSides.first { isFree($0, in: everything) } ?? Self.allSides.first { isFree($0, in: texts) }
            guard let side else { continue }
            let frame = Self.frame(of: item, on: side)
            texts.occupy(frame.insetBy(dx: -Self.spacing, dy: -Self.spacing))
            everything.occupy(frame.insetBy(dx: -Self.spacing, dy: -Self.spacing))
            placements[item.id] = Placement(frame: frame, leader: Self.leader(of: item, on: side))
            sides[item.id] = (side, item.echoTime)
        }
        lastSides = sides
        return placements
    }

    private static func leader(of item: Item, on side: Side) -> (start: CGPoint, end: CGPoint) {
        func point(_ distance: Double) -> CGPoint {
            CGPoint(x: item.position.x + side.direction.x * distance, y: item.position.y + side.direction.y * distance)
        }
        return (point(5), point(side.length))
    }

    private static func frame(of item: Item, on side: Side) -> CGRect {
        let end = leader(of: item, on: side).end
        let (width, height) = (item.size.width, item.size.height)
        let x =
            side.direction.x > 0
            ? end.x + spacing : side.direction.x < 0 ? end.x - spacing - width : end.x - width / 2
        // On the left and on the right, the line meets the first of two lines of text.
        let y =
            side.direction.x != 0
            ? end.y - height / 4 : side.direction.y < 0 ? end.y - spacing - height : end.y + spacing
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
