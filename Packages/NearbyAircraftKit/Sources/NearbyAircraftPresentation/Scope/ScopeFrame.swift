import Foundation
import NearbyAircraftCore

/// What moves on the map of a scope, at a point in time.
public struct ScopeFrame: Sendable {
    /// Where the user can tap on an aircraft.
    struct Target: Sendable {
        let id: AircraftAddress
        /// Of its last echo.
        let position: CGPoint
        /// Of the text next to it.
        let block: CGRect?
    }

    public let drawing: LineDrawing
    let targets: [Target]
    /// The indices of the names in the background that a text covers, also if it is only a part of them.
    public let coveredNames: Set<Int>

    /// - Parameter blockLayout: Remembers where the data blocks were in the last frame.
    init(of display: ScopeDisplay, _ snapshot: ScopeSnapshot, blockLayout: inout DataBlockLayout) {
        let viewport = snapshot.background.layout.viewport
        let latest = display.latestEchoes(in: viewport)
        let blocks = DataBlocks(of: latest, snapshot, &blockLayout)

        var drawing = LineDrawing()
        let edge = viewport.distanceToEdge(toward: snapshot.beam.direction)
        drawing.add(
            .line(from: viewport.center, to: viewport.point(toward: snapshot.beam.direction, distance: edge)),
            .line(width: 0.9),
            .flash,
            opacity: 0.75
        )
        let echoes = EchoDrawing(viewport: viewport, time: snapshot.time, highlighted: snapshot.highlighted)
        echoes.add(display.echoes(in: viewport), latest: latest, to: &drawing)
        echoes.mark(latest.filter { snapshot.awaited.contains($0.track.address) }, in: &drawing)
        blocks.add(to: &drawing)
        if let turn = snapshot.turn { TurnDial(turn: turn).add(around: viewport.center, to: &drawing) }
        self.drawing = drawing
        targets = blocks.targets
        let areas = blocks.areas + (snapshot.turn == nil ? [] : [TurnDial.textArea(around: viewport.center)])
        let names = snapshot.background.nameFrames.enumerated()
        coveredNames = Set(names.filter { name in areas.contains { $0.intersects(name.element) } }.map(\.offset))
    }
}

/// What surrounds the map: the captions above it, and the side view and the list below it. Nothing moves there, so it does not
/// have to be drawn in every frame.
struct ScopeSurround {
    private(set) var drawing = LineDrawing()

    init(of display: ScopeDisplay, _ snapshot: ScopeSnapshot, _ captions: ScopeCaptions) {
        let layout = snapshot.background.layout
        let latest = display.latestEchoes(in: layout.viewport)
        // The echoes below the lower edge of the map disappear behind it.
        drawing.add(.rectangle(layout.lowerArea), .area, .background)
        SideView(frame: layout.sideView, viewport: layout.viewport, units: snapshot.units)
            .add(latest, highlighted: snapshot.highlighted, to: &drawing)
        captions.add(
            in: layout,
            status: captions.status(latest.count, display.hiddenAircraft.count),
            units: snapshot.units,
            to: &drawing
        )
        PassList(snapshot).add(titled: captions.comingUp, in: layout.list, to: &drawing)
    }
}

extension ScopeDisplay {
    fileprivate func echoes(in viewport: ScopeViewport) -> [Echo] { echoes.filter { $0.isVisible(in: viewport) } }

    /// In the same order every time.
    fileprivate func latestEchoes(in viewport: ScopeViewport) -> [Echo] {
        latestEchoes.values.filter { $0.isVisible(in: viewport) }.sorted { $0.track.address < $1.track.address }
    }
}

extension ScopeDisplay.Echo {
    fileprivate func isVisible(in viewport: ScopeViewport) -> Bool {
        viewport.contains(viewport.point(of: position), margin: 10)
    }
}
