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
            .accessibilityElement()
            .accessibilityLabel("Map")
            .accessibilityChildren { ClosestFlights() }
            .overlay(alignment: .bottomTrailing) {
                // As high as on the radar. There, the button for the map is in the same place as the one for the radar here.
                views.padding().padding(.bottom, max(220, model.scope.lowerAreaHeight))
            }
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) { tools.padding() }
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
                ZStack {
                    if let playback = map.playback {
                        PlaybackControls(playback: playback, onClose: map.stopPlayback).transition(.blurReplace)
                    } else if map.selection != nil {
                        SelectionBar().transition(.blurReplace)
                    }
                }
                .padding([.horizontal, .bottom])
                .animation(.snappy, value: map.selection == nil)
                .animation(.snappy, value: map.playback == nil)
            }
            .sensoryFeedback(.selection, trigger: map.selection) { _, selection in selection != nil }
            .alert("Your location is unknown", isPresented: $isLocationMissing) {
                SettingsButton()
                Button("OK", role: .cancel) {}
            } message: {
                Text("Allow the location in the Settings app, or choose a place in the settings of this app.")
            }
    }

    private var views: some View {
        SideButtons {
            Button("My location", systemImage: "location") {
                isLocationMissing = !model.showUserOnMap(isAnimated: !reducesMotion)
            }
            Button("Radar", systemImage: "scope") { model.isMapShown = false }
            Button("Filter", systemImage: filterImage) { model.page = .mapFilter }
        }
    }

    private var tools: some View {
        SideButtons {
            Button("Playback", systemImage: "clock.arrow.circlepath") { model.page = .recordings }
            Button("Settings", systemImage: "gear") { model.page = .settings }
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

/// The selected aircraft, below the map. A tap opens its page.
private struct SelectionBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        // The name and the values change with every scan.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            if let track = model.map.selectedTrack {
                HStack(spacing: 0) {
                    Button {
                        model.page = .aircraft(track.address)
                    } label: {
                        summary(of: track)
                    }
                    .buttonStyle(.yielding)
                    .accessibilityHint("Opens its page")
                    Group {
                        Button("Keep in the center", systemImage: "target") {
                            model.map.keepCentered(track, isAnimated: !reducesMotion)
                        }
                        .disabled(model.map.isSelectionCentered)
                        Button("Close", systemImage: "xmark") { model.map.select(nil) }
                    }
                    .frame(width: 44, height: 44)
                }
                .labelStyle(.iconOnly)
                .padding(.vertical, 10)
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
    }

    private func summary(of track: Track) -> some View {
        let altitude = model.settings.units.text(altitude: track.altitude)
        return HStack(spacing: 12) {
            AircraftSymbolView(track: track)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: track.name).font(.headline)
                Text(verbatim: track.typeName).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text(verbatim: altitude)
                .font(.system(.headline, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(.height(track.altitude)))
                .contentTransition(.numericText())
                .animation(.snappy, value: altitude)
        }
    }
}

private struct PlaybackControls: View {
    @Bindable var playback: PlaybackModel
    let onClose: @MainActor () -> Void

    var body: some View {
        // The time advances on the screen while the recording is played.
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            VStack(spacing: 12) {
                Text(playback.date, format: .dateTime.weekday().hour().minute().second())
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                VStack(spacing: 6) {
                    SkyStrip(period: playback.period).frame(height: 8)
                    Slider(value: $playback.position) { Text("Time") }
                }
                HStack(spacing: 14) {
                    Button(
                        playback.isPlaying ? "Pause" : "Play",
                        systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
                    ) { playback.isPlaying.toggle() }
                    .contentTransition(.symbolEffect(.replace))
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
