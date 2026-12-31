import Foundation

/// The words on the screen of a scope, in the language of the user. The letters of the scope are Latin.
public struct ScopeCaptions: Sendable {
    let place: String
    let time: String
    /// The title of the list.
    let comingUp: String
    /// What is written below the time, for the number of aircraft on the scope and for the number of those below the horizon.
    let status: @Sendable (_ visibleCount: Int, _ hiddenCount: Int) -> [String]

    public init(
        place: String,
        time: String,
        comingUp: String,
        status: @escaping @Sendable (_ visibleCount: Int, _ hiddenCount: Int) -> [String]
    ) {
        self.place = StrokeFont.supported(place) ?? ""
        self.time = time
        self.comingUp = comingUp
        self.status = status
    }

    /// Writes everything above the map.
    func add(in layout: ScopeLayout, status: [String], units: UnitSystem, to drawing: inout LineDrawing) {
        func write(_ lines: [String], x: Double, _ alignment: LineDrawing.Alignment) {
            for (index, line) in lines.enumerated() {
                let position = CGPoint(x: x, y: layout.leadingCaption.minY + Double(index) * 12.8)
                drawing.write(
                    line,
                    at: position,
                    in: .scope,
                    index == 0 ? .ink : .dimmedInk,
                    alignment: alignment,
                    haloWidth: 4
                )
            }
        }
        let range = units.scopeText(distance: layout.viewport.range)
        write([place, range], x: layout.leadingCaption.minX, .leading)
        write([time] + status, x: layout.trailingCaption.maxX, .trailing)
    }
}

extension StrokeFont {
    static let scope = StrokeFont(height: 8.4, lineWidth: 1.2)
    static let scopeDimmed = StrokeFont(height: 8.4, lineWidth: 1.1)
    static let scopeHighlighted = StrokeFont(height: 8.4, lineWidth: 1.3)
}
