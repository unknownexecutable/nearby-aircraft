import NearbyAircraftPresentation
import SwiftUI

/// A ring that closes, in the colors of the evening sky.
struct ProgressRing: View {
    /// From 0 to 1.
    let fraction: Double
    var lineWidth = 3.0

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Color(.evening(fraction)), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.spring(duration: 0.6, bounce: 0.2), value: fraction)
        .accessibilityHidden(true)
    }
}
