import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// Draws the scope. The ground stays the same, and only the glow that moves over it changes.
struct ScopeCanvas: View {
    var body: some View {
        ZStack {
            MovingCanvas()
            SurroundCanvas()
        }
    }
}

/// The part that moves. The echoes are drawn synchronously. Otherwise, they could be a frame behind the glow.
private struct MovingCanvas: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        // What the user moves with their own finger follows it in any case.
        let interval = reducesMotion && !model.scope.isBeamHeld ? 1 : model.minimumFrameInterval ?? 1 / 60
        TimelineView(.animation(minimumInterval: interval, paused: model.isSightShown)) { timeline in
            if let snapshot = model.scopeSnapshot(at: model.clock.timestamp(of: timeline.date)) {
                let background = snapshot.background
                let ground = LineDrawingView(drawing: background.ground, background: background).equatable()
                ZStack {
                    ZStack {
                        LineDrawingView(drawing: background.surface, background: background).equatable()
                        ground
                    }
                    .mask {
                        if reducesMotion {
                            Color.white.opacity(0.6)
                        } else {
                            BeamGlow(snapshot, stops: ScopeBeam.groundGlow)
                        }
                    }
                    if !reducesMotion {
                        BeamGlow(snapshot, stops: ScopeBeam.freshLight).mask { ground }.blendMode(.plusLighter)
                        BeamGlow(snapshot, stops: ScopeBeam.haze)
                    }
                    LineDrawingView(drawing: background.overlay, background: background).equatable()
                    Canvas { @Sendable [renderer = model.scope.renderer] context, _ in
                        context.draw(renderer.frame(of: snapshot).drawing)
                    }
                }
            }
        }
    }
}

/// The captions, the side view and the list. Texts take longer to draw than anything else, so they are not part of every frame.
private struct SurroundCanvas: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: model.scope.isBeamHeld ? 0.1 : 0.5)) { timeline in
            if let snapshot = model.scopeSnapshot(at: model.clock.timestamp(of: timeline.date)) {
                let captions = captions(for: snapshot.background, at: snapshot.date)
                Canvas { @Sendable [renderer = model.scope.renderer] context, _ in
                    context.draw(renderer.surround(of: snapshot, captions))
                }
            }
        }
    }

    private func captions(for background: ScopeBackground, at date: Date) -> ScopeCaptions {
        let isUpToDate = if case .scene(_, isUpToDate: false) = model.surroundings { false } else { true }
        return ScopeCaptions(
            place: background.placeName ?? "",
            time: date.formatted(date: .omitted, time: .standard),
            comingUp: String(localized: "Coming up")
        ) { visibleCount, hiddenCount in
            guard isUpToDate else { return [String(localized: "No connection")] }
            let visible = String(localized: "\(visibleCount) aircraft")
            return hiddenCount == 0 ? [visible] : [visible, String(localized: "\(hiddenCount) below the horizon")]
        }
    }
}

/// A drawing that SwiftUI keeps until the background changes.
private struct LineDrawingView: View, Equatable {
    let drawing: LineDrawing
    let background: ScopeBackground

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.background == rhs.background }

    var body: some View { Canvas { @Sendable [drawing] context, _ in context.draw(drawing) } }
}

/// The turn that ends at the beam.
struct BeamGlow: View {
    /// Clockwise from north.
    let direction: Double
    var center = UnitPoint.center
    let stops: [ScopeBeam.GlowStop]

    var body: some View {
        AngularGradient(
            stops: stops.map { stop in
                let color = Color(red: stop.color.x, green: stop.color.y, blue: stop.color.z)
                return Gradient.Stop(color: color.opacity(stop.opacity), location: stop.location)
            },
            center: center,
            // The angles of SwiftUI begin in the east.
            startAngle: .degrees(direction - 90 - 360),
            endAngle: .degrees(direction - 90)
        )
    }
}

extension BeamGlow {
    fileprivate init(_ snapshot: ScopeSnapshot, stops: [ScopeBeam.GlowStop]) {
        self.init(
            direction: snapshot.beam.direction,
            center: UnitPoint(snapshot.background.antenna),
            stops: stops
        )
    }
}
