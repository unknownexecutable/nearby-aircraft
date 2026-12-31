import NearbyAircraftPresentation
import SwiftUI

/// Behind a ring of light, a circle opens in a view and shows what is below it. On the way back, it closes again.
struct OpeningTransition: Transition {
    let center: CGPoint?
    let reducesMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let progress = phase == .identity ? 0.0 : 1
        content
            .mask {
                Ring(center: center, progress: progress, isFrame: true)
                    .fill(style: FillStyle(eoFill: true))
                    .ignoresSafeArea()
            }
            .overlay {
                if !reducesMotion {
                    // The overlay stays there afterwards. Blurring it would cost time in every frame of the radar.
                    ForEach([(14.0, 0.12), (8, 0.25), (3, 0.9)], id: \.0) { width, opacity in
                        Ring(center: center, progress: progress).stroke(
                            Color(.flash).opacity(opacity),
                            lineWidth: width
                        )
                    }
                    .opacity(1 - progress)
                    .ignoresSafeArea()
                }
            }
            .opacity(reducesMotion ? 1 - progress : 1)
            .allowsHitTesting(phase == .identity)
    }
}

private struct Ring: Shape {
    let center: CGPoint?
    var progress: Double
    /// Whether the area around the ring belongs to the shape.
    var isFrame = false

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = center ?? CGPoint(x: rect.midX, y: rect.height * 0.45)
        let radius = progress * 1.1 * hypot(rect.width, rect.height)
        var path = isFrame ? Path(rect) : Path()
        guard radius > 0 else { return path }
        path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        return path
    }
}
