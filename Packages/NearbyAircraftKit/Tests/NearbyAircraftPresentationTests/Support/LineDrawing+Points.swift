import Foundation

@testable import NearbyAircraftPresentation

extension LineDrawing.Element {
    /// Including the control points of curves, which are never inside a curve.
    var points: [CGPoint] {
        switch self {
        case .move(let point), .line(let point): [point]
        case .curve(let end, let control1, let control2): [end, control1, control2]
        case .close: []
        }
    }
}
