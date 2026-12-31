import Foundation

/// Which parts of the screen are taken, in small squares. With hundreds of symbols, comparing all rectangles with each other
/// would take too long for a frame.
struct OccupancyGrid {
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
