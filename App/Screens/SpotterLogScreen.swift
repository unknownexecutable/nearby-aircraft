import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// What was in the area today, and every type ever.
struct SpotterLogScreen: View {
    @Environment(AppModel.self) private var model
    @State private var types: [SpotterLog.TypeCount] = []

    var body: some View {
        let today = model.spottedToday.value
        let units = model.settings.units
        List {
            Section("Today") {
                LabeledContent("Aircraft", value: today.aircraftCount, format: .number)
                LabeledContent("Military aircraft", value: today.militaryCount, format: .number)
                if let lowest = today.lowest {
                    RecordRow(title: "Lowest", aircraft: lowest, value: units.text(altitude: .feet(lowest.value)))
                }
                if let fastest = today.fastest {
                    RecordRow(title: "Fastest", aircraft: fastest, value: units.text(speed: fastest.value))
                }
            }
            if !today.newTypes.isEmpty {
                Section("New types today") {
                    ForEach(today.newTypes, id: \.self) { type in CardButton(type: type) { TypeName(type: type) } }
                }
            }
            Section("All types") {
                let maximum = types.map(\.count).max() ?? 1
                ForEach(types) { entry in
                    CardButton(type: entry.type) { TypeCountRow(entry: entry, maximum: maximum) }
                }
            }
        }
        .navigationTitle("Log")
        .task(id: today) {
            // If the log cannot be read, the last list remains.
            if let types = try? await model.core.spotterLog.types() { self.types = types }
        }
    }
}

/// Opens the card of a type.
private struct CardButton<Label: View>: View {
    let type: ShortCode
    @ViewBuilder let label: Label
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.page = .card(type)
        } label: {
            label
        }
        // Of a few types, the app only knows the code.
        .disabled(Atlas.bundled.aircraftType(type) == nil)
    }
}

/// The aircraft that was the lowest or the fastest one of the day.
private struct RecordRow: View {
    let title: LocalizedStringKey
    let aircraft: SpotterLog.Extreme
    let value: String

    var body: some View {
        CardButton(type: aircraft.type) {
            LabeledContent {
                Text(verbatim: value)
            } label: {
                Text(title)
                let type = Atlas.bundled.aircraftType(aircraft.type)?.name
                Text(verbatim: [aircraft.name, type].compactMap(\.self).joined(separator: ", "))
            }
        }
    }
}

private struct TypeName: View {
    let type: ShortCode

    var body: some View {
        HStack(spacing: 12) {
            if let symbol = AircraftSymbol(of: type, heading: 45, in: .ink) {
                LineDrawingCanvas(drawing: symbol.drawing, size: AircraftSymbol.size)
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
            }
            Text(Atlas.bundled.aircraftType(type)?.name ?? type.string)
        }
    }
}

/// How many aircraft of a type there have been, with a bar.
private struct TypeCountRow: View {
    let entry: SpotterLog.TypeCount
    /// The number for the longest bar.
    let maximum: Int

    var body: some View {
        // Of the most common types, there are a hundred times as many as of the others.
        let share = (Double(entry.count) / Double(max(1, maximum))).squareRoot()
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                TypeName(type: entry.type)
                Spacer(minLength: 8)
                Text(entry.count, format: .number).monospacedDigit().foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: LineDrawing.Color.heights(from: 0, to: 40_000).map { Color($0) },
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .mask(alignment: .leading) { Capsule().frame(width: max(4, geometry.size.width * share)) }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}
