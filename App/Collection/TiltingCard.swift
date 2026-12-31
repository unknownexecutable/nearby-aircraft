import NearbyAircraftPresentation
import SwiftUI

/// A card that leans with the device and toward the finger, so that its ink changes and light runs over it.
struct TiltingCard: View {
    let card: CardView
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.7, bounce: 0.4)))
    private var drag = 0.0

    var body: some View {
        if reducesMotion {
            card.overlay { card.light(tilt: 0) }
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
                let lean = PhoneServices.shared.lean
                let tilt = max(-1, min(1, lean.x + drag))
                card
                    .overlay { card.light(tilt: tilt) }
                    .rotation3DEffect(.degrees(9 * tilt), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
                    .rotation3DEffect(.degrees(6 * lean.y), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
            }
            .shadow(color: .black.opacity(0.6), radius: 24, y: 14)
            // The page can still be closed with a swipe that begins on the card.
            .simultaneousGesture(
                DragGesture(minimumDistance: 6).updating($drag) { value, drag, _ in drag = value.translation.width / 160
                }
            )
            .onAppear { PhoneServices.shared.startMotionUpdates(for: .card) }
            .onDisappear { PhoneServices.shared.stopMotionUpdates(for: .card) }
        }
    }
}
