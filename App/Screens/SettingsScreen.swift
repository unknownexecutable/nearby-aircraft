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
                Section { RangeSection(radius: model.settings.core.radius) }
                Section {
                    Toggle(
                        "Aircraft on the ground",
                        systemImage: "road.lanes",
                        isOn: $model.settings.core.includesGroundTraffic
                    )
                    fixedLocation
                }
                .labelStyle(.setting(0))
                Section {
                    Picker(selection: $model.settings.units) {
                        ForEach(UnitSystem.allCases, id: \.self) { Text($0.name).tag($0) }
                    } label: {
                        Label("Units", systemImage: "ruler")
                    }
                    Toggle("Keep the screen on", systemImage: "sun.max", isOn: $model.settings.keepsScreenOn)
                    Toggle("Sounds", systemImage: "speaker.wave.2", isOn: $model.settings.playsSounds)
                } header: {
                    Text("Display and sound")
                } footer: {
                    Text("There are no sounds while your iPhone is in silent mode.")
                }
                .labelStyle(.setting(0.2))
                Section {
                    Toggle(
                        "Aircraft that cross the sun",
                        systemImage: "sun.horizon",
                        isOn: $model.settings.showsSunCrossings
                    )
                } footer: {
                    Text.sunWarning
                }
                .labelStyle(.setting(0.35))
                Section {
                    Picker(selection: $model.settings.core.recordedHours) {
                        Text("Off").tag(0)
                        ForEach([1, 6, 24], id: \.self) { Text("^[\($0) hour](inflect: true)").tag($0) }
                    } label: {
                        Label("Keep the traffic for", systemImage: "clock.arrow.circlepath")
                    }
                } header: {
                    Text("Playback")
                } footer: {
                    Text("The recording stays on this device. The picture of the day needs 24 hours.")
                }
                .labelStyle(.setting(0.5))
                Section("Notifications") {
                    Toggle(
                        "Visible passes of the Space Station",
                        systemImage: "sparkle",
                        isOn: $model.settings.announcesSpaceStation
                    )
                    Toggle(
                        "Rare types that you have not seen",
                        systemImage: "square.grid.2x2",
                        isOn: $model.settings.announcesNewTypes
                    )
                    Toggle(
                        "The picture of the day in the evening",
                        systemImage: "photo",
                        isOn: $model.settings.announcesDay
                    )
                }
                .labelStyle(.setting(0.7))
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
                dataSources.labelStyle(.setting(1))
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

/// The symbols have the colors of the evening sky, from the horizon at the top of the page to the zenith.
private struct SettingLabelStyle: LabelStyle {
    let color: LineDrawing.Color

    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon.foregroundStyle(Color(color))
        }
    }
}

extension LabelStyle where Self == SettingLabelStyle {
    fileprivate static func setting(_ position: Double) -> SettingLabelStyle { .init(color: .evening(position)) }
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
