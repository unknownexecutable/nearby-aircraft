import SwiftUI
import UIKit

// UIKit tracks the center of all fingers, so the map does not jump when a second finger touches the screen. The gestures of
// SwiftUI follow the first finger only.

/// Moves the map with one or two fingers.
struct MapPanGesture: UIGestureRecognizerRepresentable {
    /// Is called at once. The pan itself begins only after the finger has moved a little.
    let onTouch: () -> Void
    /// Receives the translation since the last call.
    let onChange: (CGSize) -> Void
    let onEnd: (_ velocity: CGSize) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> MapGestureDelegate {
        MapGestureDelegate(onTouch: onTouch)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 2
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .changed:
            let translation = recognizer.translation(in: recognizer.view)
            recognizer.setTranslation(.zero, in: recognizer.view)
            onChange(CGSize(width: translation.x, height: translation.y))
        case .ended:
            let velocity = recognizer.velocity(in: recognizer.view)
            onEnd(CGSize(width: velocity.x, height: velocity.y))
        default: break
        }
    }
}

/// Zooms the map around the point between two fingers.
struct MapPinchGesture: UIGestureRecognizerRepresentable {
    /// Receives the factor since the last call.
    let onChange: (_ factor: Double, _ anchor: CGPoint) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> MapGestureDelegate { MapGestureDelegate {} }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        guard recognizer.state == .changed else { return }
        onChange(recognizer.scale, context.converter.localLocation)
        recognizer.scale = 1
    }
}

/// Lets the user move and zoom the map at the same time.
final class MapGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    private let onTouch: () -> Void

    init(onTouch: @escaping () -> Void) { self.onTouch = onTouch }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { true }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        onTouch()
        return true
    }
}
