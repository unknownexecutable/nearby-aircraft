import Foundation

/// The way from one airport to another as an arc through the sky, for a view of any size.
public struct RouteArc: Sendable, Equatable {
    /// From the departure at the lower left to the arrival at the lower right.
    public let start: CGPoint
    public let end: CGPoint
    public let control: CGPoint

    /// - Parameter margin: Between the arc and the edges.
    public init(in size: CGSize, margin: Double) {
        let bottom = size.height - margin
        start = CGPoint(x: margin, y: bottom)
        end = CGPoint(x: size.width - margin, y: bottom)
        // The top of the curve is halfway between its ends and this point.
        control = CGPoint(x: size.width / 2, y: bottom - 2 * (bottom - margin))
    }

    /// Returns where the aircraft is, and how it is turned.
    ///
    /// - Parameter progress: From 0 to 1.
    public func placement(at progress: Double) -> (position: CGPoint, angle: Double) {
        let part = progress.isFinite ? min(1, max(0, progress)) : 0
        let rest = 1 - part
        func value(_ start: Double, _ control: Double, _ end: Double) -> Double {
            rest * rest * start + 2 * rest * part * control + part * part * end
        }
        func slope(_ start: Double, _ control: Double, _ end: Double) -> Double {
            rest * (control - start) + part * (end - control)
        }
        let (dx, dy) = (slope(start.x, control.x, end.x), slope(start.y, control.y, end.y))
        return (
            CGPoint(x: value(start.x, control.x, end.x), y: value(start.y, control.y, end.y)),
            atan2(dy, dx) * 180 / .pi
        )
    }
}
