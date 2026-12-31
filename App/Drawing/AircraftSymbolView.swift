import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The shape of an aircraft in the direction of its flight and in the color of its height. The closest one is red.
struct AircraftSymbolView: View {
    let track: Track
    /// If it is known better than from the last report.
    var altitude: Altitude?
    @ScaledMetric private var size = 34
    @Environment(AppModel.self) private var model

    var body: some View {
        let isClosest = model.closestAircraft == track.address
        let color = isClosest ? LineDrawing.Color.highlight : .height(altitude ?? track.altitude)
        Group {
            if let symbol = AircraftSymbol(of: track.type, heading: track.heading, in: color) {
                LineDrawingCanvas(drawing: symbol.drawing, size: AircraftSymbol.size)
            } else {
                Image(systemName: "airplane")
                    .foregroundStyle(Color(color))
                    .rotationEffect(.degrees((track.heading ?? 90) - 90))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
