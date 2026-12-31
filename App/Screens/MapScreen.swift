import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

struct MapScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isLocationMissing = false

    private var map: MapModel { model.map }

    var body: some View {
        MapCanvas(model: map, clock: model.clock) { model.page = .airport($0) }
            .ignoresSafeArea()
            .accessibilityElement()
            .accessibilityLabel("Map")
            .accessibilityChildren { ClosestFlights() }
            .overlay(alignment: .topTrailing) { buttons.padding() }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading) {
                    if map.playback == nil {
                        TrafficLabel(coverage: model.mapCoverage.value, picture: map.picture.value, clock: model.clock)
                    }
                    if let filter = map.searchFilter {
                        Button(filter.name, systemImage: "xmark") { map.searchFilter = nil }
                            .buttonStyle(.glass)
                            .accessibilityLabel("Stop showing only \(filter.name)")
                    }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                if let playback = map.playback {
                    PlaybackControls(playback: playback, onClose: map.stopPlayback).padding()
                } else if map.selection != nil {
                    SelectionBar().padding()
                }
            }
            .alert("Your location is unknown", isPresented: $isLocationMissing) {
                SettingsButton()
                Button("OK", role: .cancel) {}
            } message: {
                Text("Allow the location in the Settings app, or choose a place in the settings of this app.")
            }
    }

    private var buttons: some View {
        GlassEffectContainer {
            VStack {
                Button("Radar", systemImage: "scope") { model.isMapShown = false }
                Button("My location", systemImage: "location") {
                    isLocationMissing = !model.showUserOnMap(isAnimated: !reducesMotion)
                }
                Button("Filter", systemImage: filterImage) { model.page = .mapFilter }
                Button("Playback", systemImage: "clock.arrow.circlepath") { model.page = .recordings }
                Button("Settings", systemImage: "gear") { model.page = .settings }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
        }
    }

    private var filterImage: String {
        model.settings.mapFilter.isEmpty
            ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
    }
}

/// VoiceOver reads the closest aircraft instead of a drawing.
struct ClosestFlights: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { timeline in
            let flights = model.scene.value?.nearbyFlights(at: model.clock.timestamp(of: timeline.date)) ?? []
            ForEach(flights.prefix(20)) { flight in
                Button {
                    model.page = .aircraft(flight.id)
                } label: {
                    NearbyFlightRow(flight: flight)
                }
            }
        }
    }
}

/// How many aircraft there are, or why there are none.
private struct TrafficLabel: View {
    let coverage: Coverage
    let picture: MapPicture?
    let clock: CoreClock

    var body: some View {
        switch coverage {
        case .loading: ProgressView()
        case .failing: Label.noConnection.font(.footnote)
        case .partial, .complete:
            if let picture {
                VStack(alignment: .leading) {
                    Text("\(picture.totalCount) aircraft")
                    if picture.hiddenCount > 0 { Text("\(picture.hiddenCount) hidden, zoom in to see them") }
                    if let reception = picture.outdatedReception(at: clock.now) {
                        LastReceptionText(date: clock.date(of: reception))
                    }
                }
                .font(.footnote)
            }
        }
    }
}

/// The selected aircraft, below the map.
private struct SelectionBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        // The name and the values change with every scan.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            if let track = model.map.selectedTrack {
                HStack {
                    VStack(alignment: .leading) {
                        Text(track.name).font(.headline)
                        Text(
                            verbatim: [track.type.string, model.settings.units.text(altitude: track.altitude)].joined(
                                separator: "  "
                            )
                        )
                        .font(.subheadline)
                    }
                    Spacer()
                    Button("Keep in the center", systemImage: "scope") {
                        model.map.keepCentered(track, isAnimated: !reducesMotion)
                    }
                    .disabled(model.map.isSelectionCentered)
                    Button("Details", systemImage: "info.circle") { model.page = .aircraft(track.address) }
                    Button("Close", systemImage: "xmark") { model.map.select(nil) }
                }
                .labelStyle(.iconOnly)
                .padding()
                .glassEffect()
            }
        }
    }
}

private struct PlaybackControls: View {
    @Bindable var playback: PlaybackModel
    let onClose: @MainActor () -> Void

    var body: some View {
        // The time advances on the screen while the recording is played.
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            VStack {
                Text(playback.date, format: .dateTime.weekday().hour().minute().second()).monospacedDigit()
                Slider(value: $playback.position) { Text("Time") }
                HStack {
                    Button(
                        playback.isPlaying ? "Pause" : "Play",
                        systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
                    ) { playback.isPlaying.toggle() }
                    Picker("Speed", selection: $playback.speed) {
                        ForEach(PlaybackClock.Speed.allCases) { speed in
                            Text(verbatim: "\(Int(speed.rawValue))×").tag(speed)
                        }
                    }
                    .pickerStyle(.segmented)
                    Button("Close", systemImage: "xmark", action: onClose)
                }
                .labelStyle(.iconOnly)
            }
            .padding()
            .glassEffect(in: .rect(cornerRadius: 24))
        }
    }
}
