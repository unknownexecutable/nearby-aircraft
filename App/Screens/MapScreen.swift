import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

struct MapScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isFilterPresented = false
    @State private var isRecordingListPresented = false
    @State private var isLocationMissing = false

    private var map: MapModel { model.map }

    var body: some View {
        MapCanvas(model: map, clock: model.clock) { model.page = .airport($0) }
            .ignoresSafeArea()
            .accessibilityElement()
            .accessibilityLabel("Map")
            .accessibilityChildren { aircraftList }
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
            .sheet(isPresented: $isFilterPresented) { FilterScreen() }
            .sheet(isPresented: $isRecordingListPresented) { RecordingsScreen() }
            .alert("Your location is unknown", isPresented: $isLocationMissing) {
                Button("OK") {}
            } message: {
                Text("Allow the location in the Settings app, or choose a place in the settings of this app.")
            }
    }

    private var buttons: some View {
        GlassEffectContainer {
            VStack {
                Button("My location", systemImage: "location") {
                    isLocationMissing = !model.showUserOnMap(isAnimated: !reducesMotion)
                }
                Button("Filter", systemImage: filterImage) { isFilterPresented = true }
                Button("Playback", systemImage: "clock.arrow.circlepath") { isRecordingListPresented = true }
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

    /// VoiceOver reads the closest aircraft instead of the drawing.
    private var aircraftList: some View {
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

/// The periods that can be played.
private struct RecordingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var periods: [RecordedPeriod] = []
    /// The one that is being loaded.
    @State private var selection: RecordedPeriod?
    @State private var isConfirmingRemoval = false
    @State private var failure: Failure?

    var body: some View {
        NavigationStack {
            List(periods.reversed()) { period in
                Button {
                    selection = period
                } label: {
                    Text(period.start..<period.end, format: .interval)
                }
            }
            .disabled(selection != nil)
            .overlay {
                if selection != nil {
                    ProgressView()
                } else if periods.isEmpty {
                    ContentUnavailableView(
                        "No recordings",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("The app records the traffic while it is open.")
                    )
                }
            }
            .navigationTitle("Playback")
            .toolbar {
                Button("Delete all", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                    .disabled(periods.isEmpty)
            }
            .confirmationDialog("Delete all recordings?", isPresented: $isConfirmingRemoval) {
                Button("Delete", role: .destructive) { Task { await erase() } }
            }
            .alert(for: $failure)
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
        // Closing the page cancels it.
        .task(id: selection) { if let selection { await play(selection) } }
    }

    private func load() async {
        do {
            periods = try await model.core.recorder.periods()
        } catch {
            failure = Failure("The recordings cannot be read.", error)
        }
    }

    private func play(_ period: RecordedPeriod) async {
        do {
            try await model.map.play(period.start...period.end)
            dismiss()
        } catch is CancellationError {
            // The user has closed the page.
        } catch {
            failure = Failure("The recording cannot be read.", error)
            selection = nil
        }
    }

    private func erase() async {
        do {
            try await model.core.recorder.erase()
        } catch {
            failure = Failure("The recordings could not be deleted.", error)
        }
        await load()
    }
}
