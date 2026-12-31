import Foundation
import NearbyAircraftCore

/// The aircraft that will fly over the user, with a countdown for each.
struct PassList {
    private let passes: [UpcomingPass]
    private let snapshot: ScopeSnapshot

    init(_ snapshot: ScopeSnapshot) {
        self.snapshot = snapshot
        passes = (snapshot.scene?.overheadPasses ?? []).filter { $0.time > snapshot.time }
    }

    func add(titled title: String, in frame: CGRect, to drawing: inout LineDrawing) {
        guard !passes.isEmpty else { return }
        drawing.write(title, at: frame.origin, in: .scope, .dimmedInk)
        for (index, pass) in passes.prefix(ScopeLayout.rowCount - 1).enumerated() {
            let text = AircraftText(pass.track, pass.track.altitude, snapshot.units)
            let (font, color): (StrokeFont, LineDrawing.Color) =
                pass.id == snapshot.highlighted ? (.scopeHighlighted, .highlight) : (.scope, .ink)
            func position(_ part: Double) -> CGPoint {
                CGPoint(
                    x: frame.minX + part * frame.width,
                    y: frame.minY + ScopeLayout.rowHeight * Double(index + 1)
                )
            }
            drawing.write(text.name, at: position(0), in: font, color)
            drawing.write(text.type, at: position(0.22), in: .scopeDimmed, .dimmedInk)
            let isHighlighted = pass.id == snapshot.highlighted
            drawing.write(
                text.values,
                at: position(0.38),
                in: font,
                isHighlighted ? .highlight : .height(pass.track.altitude)
            )
            drawing.write(countdown(to: pass), at: position(1), in: font, color, alignment: .trailing)
        }
    }

    private func countdown(to pass: UpcomingPass) -> String {
        let seconds = Int((pass.time - snapshot.time).rounded(.up))
        return "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + String(seconds % 60)
    }
}
