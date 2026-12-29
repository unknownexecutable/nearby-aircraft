import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// What the user has seen today, and every type ever.
struct SpotterLogScreen: View {
    @Environment(AppModel.self) private var model
    @State private var types: [SpotterLog.TypeCount] = []

    var body: some View {
        let today = model.spottedToday.value
        let units = model.settings.units
        NavigationStack {
            List {
                Section("Today") {
                    LabeledContent("Aircraft", value: today.aircraftCount, format: .number)
                    LabeledContent("Military aircraft", value: today.militaryCount, format: .number)
                    if let lowest = today.lowest {
                        LabeledContent("Lowest", value: "\(lowest.name), \(units.text(altitude: .feet(lowest.value)))")
                    }
                    if let fastest = today.fastest {
                        LabeledContent("Fastest", value: "\(fastest.name), \(units.text(speed: fastest.value))")
                    }
                    if !today.newTypes.isEmpty {
                        LabeledContent("New types", value: today.newTypes.map(\.string).formatted())
                    }
                }
                Section("All types") {
                    ForEach(types) { LabeledContent($0.type.string, value: $0.count, format: .number) }
                }
            }
            .navigationTitle("Log")
            .task(id: today) {
                // If the log cannot be read, the last list remains.
                if let types = try? await model.core.spotterLog.types() { self.types = types }
            }
        }
    }
}
