import Foundation
import NearbyAircraftCore

/// The texts next to the echoes of the most important aircraft.
struct DataBlocks {
    private struct Block {
        let text: AircraftText
        let placement: DataBlockLayout.Placement
        let isHighlighted: Bool
        /// Tells how high the aircraft is.
        let valuesColor: LineDrawing.Color
    }

    private let blocks: [Block]
    /// The most important ones first.
    let targets: [ScopeFrame.Target]
    /// What the texts cover.
    var areas: [CGRect] { blocks.map { Self.area(of: $0.placement) } }

    /// More of them would hide the traffic.
    private static let maximumCount = 14
    private static let lineHeight = StrokeFont.scope.height + 3.4
    private static let typeSpacing = 4.0

    init(of echoes: [ScopeDisplay.Echo], _ snapshot: ScopeSnapshot, _ blockLayout: inout DataBlockLayout) {
        let layout = snapshot.background.layout
        let viewport = layout.viewport
        /// The user would rather know about an airliner in the distance than about a small aircraft nearby.
        func rank(_ echo: ScopeDisplay.Echo) -> Double {
            let id = echo.track.address
            if id == snapshot.highlighted { return 0 }
            let rank = echo.position.distance / echo.track.echoSize
            // Those that the user is waiting for come before all others.
            return snapshot.awaited.contains(id) ? rank / 1000 : rank
        }
        let important = echoes.map { (echo: $0, rank: rank($0)) }.sorted { $0.rank < $1.rank }.map(\.echo)
        let texts = important.prefix(Self.maximumCount).map {
            (id: $0.track.address, text: AircraftText($0.track, $0.altitude, snapshot.units), altitude: $0.altitude)
        }
        let placements = blockLayout.place(
            zip(important, texts).map { echo, text in
                .init(
                    id: text.id,
                    echoTime: echo.time,
                    position: viewport.point(of: echo.position),
                    size: Self.size(of: text.text)
                )
            },
            around: important.map { viewport.point(of: $0.position) },
            obstacles: [
                layout.leadingCaption, layout.trailingCaption,
                CGRect(origin: viewport.center, size: .zero).insetBy(dx: -9, dy: -9),
            ] + (snapshot.turn == nil ? [] : [TurnDial.textArea(around: viewport.center)]),
            avoiding: snapshot.background.nameFrames,
            in: viewport.bounds
        )
        blocks = texts.compactMap { id, text, altitude in
            placements[id].map { placement in
                let isHighlighted = id == snapshot.highlighted
                return Block(
                    text: text,
                    placement: placement,
                    isHighlighted: isHighlighted,
                    valuesColor: isHighlighted ? .highlight : .height(altitude)
                )
            }
        }
        targets = important.map { echo in
            let id = echo.track.address
            return .init(id: id, position: viewport.point(of: echo.position), block: placements[id]?.frame)
        }
    }

    private static func area(of placement: DataBlockLayout.Placement) -> CGRect {
        placement.frame.insetBy(dx: -3, dy: -3)
    }

    private static func size(of text: AircraftText) -> CGSize {
        let typeWidth = text.type.isEmpty ? 0 : typeSpacing + StrokeFont.scopeDimmed.width(of: text.type)
        let width = max(StrokeFont.scope.width(of: text.name) + typeWidth, StrokeFont.scope.width(of: text.values))
        return CGSize(width: width, height: lineHeight + StrokeFont.scope.height)
    }

    func add(to drawing: inout LineDrawing) {
        // A line can cross the text of another aircraft.
        let leaders = blocks.map(\.placement.leader)
        drawing.add(
            leaders.flatMap { [LineDrawing.Element].line(from: $0.start, to: $0.end) },
            .line(width: 0.8),
            .phosphor,
            opacity: 0.6
        )
        for block in blocks {
            let (text, frame) = (block.text, block.placement.frame)
            // Otherwise, the text could not be read above the echoes of the ground.
            drawing.add(.roundedRectangle(Self.area(of: block.placement), radius: 3), .area, .background, opacity: 0.72)
            let (font, color): (StrokeFont, LineDrawing.Color) =
                block.isHighlighted ? (.scopeHighlighted, .highlight) : (.scope, .ink)
            drawing.write(text.name, at: frame.origin, in: font, color)
            let typeX = frame.minX + font.width(of: text.name) + Self.typeSpacing
            drawing.write(text.type, at: CGPoint(x: typeX, y: frame.minY), in: .scopeDimmed, .dimmedInk)
            drawing.write(
                text.values,
                at: CGPoint(x: frame.minX, y: frame.minY + Self.lineHeight),
                in: font,
                block.valuesColor
            )
        }
    }
}
