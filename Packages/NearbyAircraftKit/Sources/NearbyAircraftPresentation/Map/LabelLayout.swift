import Foundation
import NearbyAircraftCore

/// Finds room for the names of the aircraft and places next to their symbols, without any overlaps.
///
/// A name that is on the screen stays there on the same side as long as possible. Otherwise the names would flicker while the
/// aircraft move.
public struct LabelLayout: Sendable {
    public struct Item: Sendable {
        public enum ID: Sendable, Hashable {
            case aircraft(AircraftAddress)
            case place(String)
        }

        public let id: ID
        public let text: String
        public let position: CGPoint
        /// The highest priorities get their names first.
        public let priority: Int

        public init(_ symbol: MapFrame.Symbol, priority: Int) {
            id = .aircraft(symbol.id)
            text = symbol.track.name
            position = symbol.position
            self.priority = priority
        }

        public init(_ place: MapPlace, priority: Int) {
            id = .place(place.name)
            text = place.name
            position = place.position
            self.priority = priority
        }
    }

    public struct Label: Sendable, Identifiable {
        public let id: Item.ID
        public let text: String
        public let frame: CGRect
    }

    private enum Side: CaseIterable { case right, left, below, above }

    /// The size of a character in the monospaced font of the names.
    private let characterSize: CGSize
    private let symbolSize: Double
    private var sides: [Item.ID: Side] = [:]

    private static let spacing = 3.0

    public init(characterSize: CGSize, symbolSize: Double) {
        self.characterSize = characterSize
        self.symbolSize = symbolSize
    }

    /// - Parameters:
    ///   - items: Of the same priority, the first ones are the most important.
    ///   - symbols: The positions of all symbols, which no name may cover.
    ///   - limit: The maximum number of names.
    public mutating func place(_ items: [Item], around symbols: [CGPoint], in size: CGSize, limit: Int) -> [Label] {
        var grid = OccupancyGrid(size)
        for symbol in symbols { grid.occupy(symbolFrame(at: symbol)) }
        let order = items.indices.sorted { left, right in
            let (a, b) = (items[left], items[right])
            if a.priority != b.priority { return a.priority > b.priority }
            if (sides[a.id] == nil) != (sides[b.id] == nil) { return sides[a.id] != nil }
            return left < right
        }
        var labels: [Label] = []
        var newSides: [Item.ID: Side] = [:]
        for index in order {
            guard labels.count < limit else { break }
            let item = items[index]
            for side in [sides[item.id]].compactMap(\.self) + Side.allCases {
                let frame = frame(of: item.text, on: side, of: symbolFrame(at: item.position))
                guard grid.isFree(frame) else { continue }
                grid.occupy(frame)
                labels.append(Label(id: item.id, text: item.text, frame: frame))
                newSides[item.id] = side
                break
            }
        }
        sides = newSides
        return labels
    }

    private func symbolFrame(at position: CGPoint) -> CGRect {
        CGRect(
            x: position.x - symbolSize / 2,
            y: position.y - symbolSize / 2,
            width: symbolSize,
            height: symbolSize
        )
    }

    private func frame(of text: String, on side: Side, of symbol: CGRect) -> CGRect {
        let size = CGSize(width: Double(text.count) * characterSize.width, height: characterSize.height)
        let origin =
            switch side {
            case .right: CGPoint(x: symbol.maxX + Self.spacing, y: symbol.midY - size.height / 2)
            case .left: CGPoint(x: symbol.minX - Self.spacing - size.width, y: symbol.midY - size.height / 2)
            case .below: CGPoint(x: symbol.midX - size.width / 2, y: symbol.maxY + Self.spacing)
            case .above: CGPoint(x: symbol.midX - size.width / 2, y: symbol.minY - Self.spacing - size.height)
            }
        return CGRect(origin: origin, size: size)
    }
}

/// Which parts of the screen are taken, in small squares. With hundreds of symbols, comparing all rectangles with each other
/// would take too long for a frame.
private struct OccupancyGrid {
    private let screen: CGRect
    private let columnCount: Int
    private var isOccupied: [Bool]

    private static let squareSize = 4.0

    init(_ size: CGSize) {
        screen = CGRect(origin: .zero, size: size)
        columnCount = Int(size.width / Self.squareSize) + 1
        isOccupied = Array(repeating: false, count: columnCount * (Int(size.height / Self.squareSize) + 1))
    }

    /// Whether a rectangle is completely on the screen and touches nothing.
    func isFree(_ rect: CGRect) -> Bool {
        guard screen.contains(rect) else { return false }
        let squares = squares(in: rect)
        return !squares.rows.contains { row in
            squares.columns.contains { isOccupied[row * columnCount + $0] }
        }
    }

    mutating func occupy(_ rect: CGRect) {
        let visibleRect = rect.intersection(screen)
        guard !visibleRect.isEmpty else { return }
        let squares = squares(in: visibleRect)
        for row in squares.rows { for column in squares.columns { isOccupied[row * columnCount + column] = true } }
    }

    private func squares(in rect: CGRect) -> (rows: ClosedRange<Int>, columns: ClosedRange<Int>) {
        func index(_ value: Double) -> Int { Int(value / Self.squareSize) }
        return (index(rect.minY)...index(rect.maxY), index(rect.minX)...index(rect.maxX))
    }
}
