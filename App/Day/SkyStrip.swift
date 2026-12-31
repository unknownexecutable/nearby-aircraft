import NearbyAircraftPresentation
import SwiftUI

/// The colors that the sky has between two moments.
struct SkyStrip: View {
    let period: ClosedRange<Date>
    @Environment(AppModel.self) private var model

    var body: some View {
        let light = model.dayLight(on: period.lowerBound)
        let colors = light?.colors(from: period.lowerBound, to: period.upperBound).map {
            Color(red: $0.x, green: $0.y, blue: $0.z)
        }
        Capsule()
            .fill(LinearGradient(colors: colors ?? [Color(.dimmedInk)], startPoint: .leading, endPoint: .trailing))
            .overlay { Capsule().strokeBorder(Color(.ink).opacity(0.25)) }
            .accessibilityHidden(true)
    }
}
