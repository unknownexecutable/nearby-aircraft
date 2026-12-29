import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Surroundings") {
                    Picker("Radius", selection: $model.settings.core.radius) {
                        ForEach([5, 10, 25, 50, 100], id: \.self) { radius in
                            Text(model.settings.units.text(distance: Double(radius))).tag(radius)
                        }
                    }
                    Toggle("Aircraft on the ground", isOn: $model.settings.core.includesGroundTraffic)
                    fixedLocation
                }
                Section("Display") {
                    Picker("Units", selection: $model.settings.units) {
                        ForEach(UnitSystem.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    Toggle("Keep the screen on", isOn: $model.settings.keepsScreenOn)
                }
                Section {
                    Picker("Keep the traffic for", selection: $model.settings.core.recordedHours) {
                        Text("Off").tag(0)
                        ForEach([1, 6, 24], id: \.self) { Text("^[\($0) hour](inflect: true)").tag($0) }
                    }
                } header: {
                    Text("Playback")
                } footer: {
                    Text("The recording stays on this device.")
                }
                Section { Toggle("Announce the Space Station", isOn: $model.settings.announcesSpaceStation) }
                dataSources
            }
            .navigationTitle("Settings")
        }
        .alert("Notifications are turned off", isPresented: $model.isSpaceStationPermissionMissing) {
            Button("OK") {}
        } message: {
            Text("Allow them in the Settings app.")
        }
    }

    @ViewBuilder
    private var fixedLocation: some View {
        if model.settings.core.fixedLocation != nil {
            Button("Use my location") { model.settings.core.fixedLocation = nil }
        } else {
            Button("Use the center of the map instead of my location") {
                model.settings.core.fixedLocation = model.map.viewport.center
            }
        }
    }

    private var dataSources: some View {
        Section("Data sources") {
            ForEach(DataSource.all) { source in
                LabeledContent {
                    Text(source.license)
                } label: {
                    if let url = source.url { Link(source.name, destination: url) } else { Text(source.name) }
                }
            }
        }
    }
}

extension UnitSystem {
    fileprivate var name: LocalizedStringResource {
        switch self {
        case .aviation: "Aviation"
        case .metric: "Metric"
        case .imperial: "Imperial"
        }
    }
}
