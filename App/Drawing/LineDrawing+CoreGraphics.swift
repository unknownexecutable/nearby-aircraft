import CoreGraphics
import NearbyAircraftPresentation
import SwiftUI

extension CGContext {
    /// Does the same as the function of `GraphicsContext`, but not on the main thread.
    func draw(_ drawing: LineDrawing) {
        setLineJoin(.round)
        for shape in drawing.shapes {
            let color = shape.color.components
            setStrokeColor(red: color.x, green: color.y, blue: color.z, alpha: shape.opacity)
            setFillColor(red: color.x, green: color.y, blue: color.z, alpha: shape.opacity)
            addPath(Path(shape.elements).cgPath)
            switch shape.style {
            case .line(let width, let isRounded): strokePath(width, isRounded ? .round : .butt)
            case .dashedLine: strokePath(0.6, .butt, dash: [1.6, 2.6])
            case .area: fillPath(using: .evenOdd)
            case .silhouette: fillPath()
            }
        }
    }

    private func strokePath(_ width: Double, _ cap: CGLineCap, dash: [CGFloat] = []) {
        setLineWidth(width)
        setLineCap(cap)
        setLineDash(phase: 0, lengths: dash)
        strokePath()
    }
}
