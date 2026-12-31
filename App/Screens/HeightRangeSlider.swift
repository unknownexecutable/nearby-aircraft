import NearbyAircraftPresentation
import SwiftUI

/// Chooses a range of heights along the colors that stand for them.
struct HeightRangeSlider: View {
    @Binding var range: HeightRange
    let units: UnitSystem
    @State private var movedLimit: HeightRange.Limit?

    private static let knobSize = CGSize(width: 38, height: 26)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: text(of: .lowest))
                Spacer()
                Text(verbatim: text(of: .highest))
            }
            .font(.headline.monospacedDigit())
            .contentTransition(.numericText())
            .animation(.snappy, value: range)
            .accessibilityHidden(true)
            GeometryReader { geometry in
                let width = max(1, geometry.size.width - Self.knobSize.width)
                let (start, end) = (range.position(of: .lowest) * width, range.position(of: .highest) * width)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12)).frame(height: 8)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: HeightRange.colors.map { Color($0) },
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 8)
                        .mask(alignment: .leading) {
                            Capsule().frame(width: end - start + Self.knobSize.width).offset(x: start)
                        }
                    ForEach(HeightRange.Limit.allCases, id: \.self) { knob(for: $0, in: width) }
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    PanGesture {
                        move($0, in: width)
                    } onEnd: { _ in
                        movedLimit = nil
                    }
                )
            }
            .frame(height: 44)
        }
        .sensoryFeedback(.selection, trigger: range)
    }

    private func move(_ pan: PanGesture.Value, in width: Double) {
        // The end of the track is half a knob away from the edge.
        let (start, position) = (
            (pan.startLocation.x - Self.knobSize.width / 2) / width, (pan.location.x - Self.knobSize.width / 2) / width
        )
        let limit = movedLimit ?? range.limit(closestTo: start, isMovingUp: pan.translation.width > 0)
        movedLimit = limit
        range.move(limit, to: position, in: units)
    }

    private func knob(for limit: HeightRange.Limit, in width: Double) -> some View {
        let isMoved = movedLimit == limit
        return Capsule()
            .fill(.white.opacity(isMoved ? 0.3 : 1))
            .frame(width: Self.knobSize.width, height: Self.knobSize.height)
            .glassEffect(.regular.interactive(), in: .capsule)
            .scaleEffect(isMoved ? 1.25 : 1)
            .animation(.snappy(duration: 0.25), value: isMoved)
            .offset(x: range.position(of: limit) * width)
            .accessibilityElement()
            .accessibilityLabel(limit == .lowest ? "Lowest altitude" : "Highest altitude")
            .accessibilityValue(text(of: limit))
            .accessibilityAdjustableAction { direction in
                range.move(limit, by: direction == .increment ? 1 : -1, in: units)
            }
    }

    private func text(of limit: HeightRange.Limit) -> String {
        switch limit {
        case .lowest: range.lowest.map(units.text(length:)) ?? String(localized: "Ground")
        case .highest: range.highest.map(units.text(length:)) ?? String(localized: "No limit")
        }
    }
}
