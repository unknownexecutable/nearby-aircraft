import Foundation
import NearbyAircraftCore
import Synchronization

/// Draws the scope. SwiftUI asks for it on different threads.
public final class ScopeRenderer: Sendable {
    /// What is kept from one frame to the next.
    private struct State {
        var display = ScopeDisplay()
        var blockLayout = DataBlockLayout()
        var targets: [ScopeFrame.Target] = []
    }

    private let state = Mutex(State())

    init() {}

    public func frame(of snapshot: ScopeSnapshot) -> ScopeFrame {
        state.withLock { state in
            if snapshot.turn == nil {
                state.display.advance(to: snapshot.time, date: snapshot.date, in: snapshot.scene)
            }
            let display = Self.turnedDisplay(for: snapshot) ?? state.display
            let frame = ScopeFrame(of: display, snapshot, blockLayout: &state.blockLayout)
            state.targets = frame.targets
            return frame
        }
    }

    /// Returns what surrounds the map, for the aircraft of the latest frame. Twice a second is enough.
    public func surround(of snapshot: ScopeSnapshot, _ captions: ScopeCaptions) -> LineDrawing {
        ScopeSurround(of: Self.turnedDisplay(for: snapshot) ?? state.withLock(\.display), snapshot, captions).drawing
    }

    private static func turnedDisplay(for snapshot: ScopeSnapshot) -> ScopeDisplay? {
        snapshot.turn.map { ScopeDisplay(at: snapshot.time, after: $0, in: snapshot.scene) }
    }

    /// Returns the aircraft that the user has most likely meant with a tap.
    ///
    /// - Parameter tolerance: A finger covers more than an echo, so the closest one within this distance counts.
    func aircraft(at point: CGPoint, tolerance: Double = 30) -> AircraftAddress? {
        func distance(_ target: ScopeFrame.Target) -> Double {
            hypot(target.position.x - point.x, target.position.y - point.y)
        }
        let targets = state.withLock(\.targets)
        if let block = targets.first(where: { $0.block?.contains(point) == true }) { return block.id }
        guard let closest = targets.min(by: { distance($0) < distance($1) }), distance(closest) <= tolerance else {
            return nil
        }
        return closest.id
    }
}
