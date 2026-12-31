import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The shape of an aircraft type, for a rule or a group. Without a type, the content takes its place.
struct TypeSymbol<Placeholder: View>: View {
    let type: ShortCode?
    @ViewBuilder let placeholder: Placeholder
    @ScaledMetric private var size = 34

    var body: some View {
        let color = LineDrawing.Color.evening(0.1)
        Group {
            if let type, let symbol = AircraftSymbol(of: type, heading: 0, in: color) {
                LineDrawingCanvas(drawing: symbol.drawing, size: AircraftSymbol.size)
            } else {
                placeholder.font(.title3).foregroundStyle(Color(color))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
