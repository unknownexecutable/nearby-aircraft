import SwiftUI
import UIKit

/// A drag on a part of a page that scrolls. With the gesture of SwiftUI, either the page would not scroll any more, or it would
/// take the finger away from the part.
struct PanGesture: UIGestureRecognizerRepresentable {
    enum Directions: Sendable {
        /// The page keeps the vertical movements.
        case horizontal
        case all
    }

    struct Value {
        /// In the view.
        let location: CGPoint
        let translation: CGSize
        /// In points per second.
        let velocity: CGSize

        var startLocation: CGPoint { CGPoint(x: location.x - translation.width, y: location.y - translation.height) }

        /// Where a flick ends.
        var predictedEndTranslation: CGSize {
            CGSize(width: translation.width + velocity.width / 4, height: translation.height + velocity.height / 4)
        }
    }

    var directions = Directions.horizontal
    let onChange: (Value) -> Void
    /// Receives `nil` if iOS has ended the gesture, for example because a call comes in.
    let onEnd: (Value?) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> PanGestureDelegate { PanGestureDelegate(directions) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let (translation, velocity) = (
            recognizer.translation(in: recognizer.view), recognizer.velocity(in: recognizer.view)
        )
        let value = Value(
            location: context.converter.localLocation,
            translation: CGSize(width: translation.x, height: translation.y),
            velocity: CGSize(width: velocity.x, height: velocity.y)
        )
        switch recognizer.state {
        case .began, .changed: onChange(value)
        case .ended: onEnd(value)
        case .cancelled, .failed: onEnd(nil)
        default: break
        }
    }
}

/// Decides to whom a movement belongs as soon as it begins.
final class PanGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    private let directions: PanGesture.Directions

    init(_ directions: PanGesture.Directions) { self.directions = directions }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard directions == .horizontal, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: pan.view)
        return abs(velocity.x) > abs(velocity.y)
    }

    /// The page only scrolls, closes or goes back if the movement does not belong to the view.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { otherGestureRecognizer is UIPanGestureRecognizer }
}
