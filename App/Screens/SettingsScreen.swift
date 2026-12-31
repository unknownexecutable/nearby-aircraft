import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import UIKit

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
                Section {
                    Picker("Units", selection: $model.settings.units) {
                        ForEach(UnitSystem.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    Toggle("Keep the screen on", isOn: $model.settings.keepsScreenOn)
                    Toggle("Sounds", isOn: $model.settings.playsSounds)
                } header: {
                    Text("Display and sound")
                } footer: {
                    Text("There are no sounds while your iPhone is in silent mode.")
                }
                Section {
                    Toggle("Aircraft that cross the sun", isOn: $model.settings.showsSunCrossings)
                } footer: {
                    Text.sunWarning
                }
                Section {
                    Picker("Keep the traffic for", selection: $model.settings.core.recordedHours) {
                        Text("Off").tag(0)
                        ForEach([1, 6, 24], id: \.self) { Text("^[\($0) hour](inflect: true)").tag($0) }
                    }
                } header: {
                    Text("Playback")
                } footer: {
                    Text("The recording stays on this device. The picture of the day needs 24 hours.")
                }
                Section("Notifications") {
                    Toggle("Visible passes of the Space Station", isOn: $model.settings.announcesSpaceStation)
                    Toggle("Rare types that you have not seen", isOn: $model.settings.announcesNewTypes)
                    Toggle("The picture of the day in the evening", isOn: $model.settings.announcesDay)
                }
                Section {
                    TextField(
                        "Address",
                        text: $model.settings.core.receiverAddress,
                        prompt: Text(verbatim: "raspberrypi.local")
                    )
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.done)
                    if let status = model.receiverStatus.value {
                        LabeledContent("Status") { Text(status.name) }
                        // iOS only asks once whether the app may use the local network.
                        if status == .noNetworkAccess { SettingsButton() }
                    }
                } header: {
                    Text("Your receiver")
                } footer: {
                    Text(
                        "A receiver with tar1090 or PiAware in your network. It also finds aircraft that no server knows."
                    )
                }
                dataSources
            }
            .navigationTitle("Settings")
        }
        .alert("Notifications are turned off", isPresented: $model.isNotificationPermissionMissing) {
            SettingsButton()
            Button("OK", role: .cancel) {}
        } message: {
            Text("Allow them in the Settings app.")
        }
    }

    @ViewBuilder
    private var fixedLocation: some View {
        if model.settings.core.fixedLocation != nil {
            Button("Use my location", systemImage: "location") { model.settings.core.fixedLocation = nil }
        } else {
            Button("Use the center of the map instead of my location", systemImage: "mappin.and.ellipse") {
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
                    if let url = source.url {
                        Link(destination: url) { Label(source.name, systemImage: "link") }
                    } else {
                        Text(source.name)
                    }
                }
            }
        }
    }
}

extension Text {
    static var sunWarning: Text {
        Text(
            """
            Never look at the sun, not even for a moment. Cameras, binoculars and telescopes need a solar filter in front of \
            the lens.
            """
        )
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
