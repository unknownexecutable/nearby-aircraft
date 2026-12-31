import NearbyAircraftPresentation
import SwiftUI

/// Sets how far the app looks. The dial shows what is in the air there at the moment.
struct RangeSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The position of the slider. The engine only learns of it when the slider rests, because it loads the traffic again.
    @State private var index = 0.0

    private var radius: Int { AppSettings.radii[Int(index)] }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let time = model.clock.timestamp(of: timeline.date)
            let dial = RangeDial(model.ownScene?.nearbyFlights(at: time) ?? [], closest: model.closestAircraft)
            let isLoaded = Double(radius) <= model.ownScene?.area.radius ?? 0
            VStack(spacing: 4) {
                RangeDialView(dial: dial, zoom: log2(Double(radius)))
                    .frame(maxWidth: 260)
                    .animation(reducesMotion ? nil : .spring(duration: 0.8, bounce: 0.25), value: radius)
                    .padding(.bottom, 10)
                Text(model.settings.units.text(distance: Double(radius)))
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(radius)))
                Group {
                    if isLoaded {
                        Text("^[\(dial.count(within: Double(radius))) aircraft](inflect: true) around you right now")
                            .contentTransition(.numericText())
                    } else {
                        Text("Looking around you")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .animation(.snappy, value: radius)
            .animation(.smooth, value: isLoaded)
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        Slider(value: $index, in: 0...Double(AppSettings.radii.count - 1), step: 1) { Text("Radius") }
            .accessibilityValue(model.settings.units.text(distance: Double(radius)))
            .sensoryFeedback(.selection, trigger: radius)
            .onAppear { index = Double(AppSettings.radii.firstIndex(of: model.settings.core.radius) ?? 0) }
            .task(id: index) {
                guard (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
                model.settings.core.radius = radius
            }
            .onDisappear { model.settings.core.radius = radius }
    }
}

/// The rings run to their new places.
private struct RangeDialView: View, Animatable {
    let dial: RangeDial
    /// The logarithm of the range, so that every step feels equally large.
    var zoom: Double

    nonisolated var animatableData: Double {
        get { zoom }
        set { zoom = newValue }
    }

    var body: some View { LineDrawingCanvas(drawing: dial.drawing(range: exp2(zoom)), size: RangeDial.size) }
}
