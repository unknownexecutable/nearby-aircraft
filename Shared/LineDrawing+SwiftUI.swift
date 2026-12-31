import CoreGraphics
import NearbyAircraftPresentation
import SwiftUI

extension GraphicsContext {
    func draw(_ drawing: LineDrawing) {
        for shape in drawing.shapes {
            let path = Path(shape.elements)
            let shading = Shading.color(Color(shape.color).opacity(shape.opacity))
            switch shape.style {
            case .line(let width, let isRounded):
                let style = StrokeStyle(lineWidth: width, lineCap: isRounded ? .round : .butt, lineJoin: .round)
                stroke(path, with: shading, style: style)
            case .dashedLine: stroke(path, with: shading, style: StrokeStyle(lineWidth: 0.6, dash: [1.6, 2.6]))
            case .area: fill(path, with: shading, style: FillStyle(eoFill: true))
            case .silhouette: fill(path, with: shading)
            }
        }
    }
}

/// A drawing that is as large as the place that it gets.
struct LineDrawingCanvas: View {
    let drawing: LineDrawing
    let size: CGSize

    var body: some View {
        Canvas { @Sendable [drawing, size] context, canvasSize in
            context.scaleBy(x: canvasSize.width / size.width, y: canvasSize.height / size.height)
            context.draw(drawing)
        }
        .aspectRatio(size, contentMode: .fit)
    }
}

extension Path {
    init(_ elements: [LineDrawing.Element]) {
        self.init { path in
            for element in elements {
                switch element {
                case .move(let point): path.move(to: point)
                case .line(let point): path.addLine(to: point)
                case .curve(let end, let control1, let control2):
                    path.addCurve(to: end, control1: control1, control2: control2)
                case .close: path.closeSubpath()
                }
            }
        }
    }
}

extension UnitPoint {
    /// - Parameter position: Each coordinate is a part of the size, from 0 to 1.
    init(_ position: SIMD2<Double>) { self.init(x: position.x, y: position.y) }
}
