import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The sky above the user.
struct NearbyScreen: View {
    @Environment(AppModel.self) private var model
    @State private var sky: SkyConditions?

    var body: some View {
        NavigationStack {
            // The aircraft move all the time.
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                List {
                    if let flight = model.followedFlight.value {
                        Section("Followed flight") { FollowedFlightRow(flight: flight) }
                    }
                    switch model.surroundings {
                    case .scene(let scene, let isUpToDate):
                        let time = model.clock.timestamp(of: timeline.date)
                        if !isUpToDate {
                            Label.noConnection
                        } else if let reception = scene.outdatedReception(at: time) {
                            LastReceptionText(date: model.clock.date(of: reception))
                        }
                        contents(of: scene, at: time)
                    case .loading: ContentUnavailableView { ProgressView() }
                    case .noConnection: ContentUnavailableView { Label.noConnection }
                    case .locationDenied:
                        ContentUnavailableView(
                            "The location is turned off",
                            systemImage: "location.slash",
                            description: Text(
                                "Allow the location in the Settings app, or choose a place in the settings of this app."
                            )
                        )
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.isLocationApproximate {
                    Text("The app only knows your approximate location. Distances and directions can be wrong.")
                        .font(.footnote)
                        .padding()
                        .glassEffect()
                }
            }
            .navigationTitle("Nearby")
            .toolbar { Button("Settings", systemImage: "gear") { model.page = .settings } }
            .foregroundTask { for await conditions in model.core.skyConditions() { sky = conditions } }
        }
    }

    @ViewBuilder
    private func contents(of scene: SkyScene, at time: Timestamp) -> some View {
        events(in: scene, after: time)
        if let sky { SkySection(sky: sky) }
        let flights = scene.nearbyFlights(at: time)
        Section("Aircraft") {
            if flights.isEmpty { Text("No aircraft within \(model.settings.units.text(distance: scene.area.radius))") }
            ForEach(flights) { flight in
                Button {
                    model.page = .aircraft(flight.id)
                } label: {
                    NearbyFlightRow(flight: flight)
                }
            }
        }
    }

    @ViewBuilder
    private func events(in scene: SkyScene, after time: Timestamp) -> some View {
        let passes = scene.overheadPasses.filter { $0.time > time }
        let landings = scene.landings.filter { $0.time > time }
        if !passes.isEmpty || !landings.isEmpty {
            Section("Soon") {
                ForEach(passes) { pass in
                    let direction = pass.position.bearing.compassText
                    CountdownRow(
                        title: "\(pass.track.name) passes overhead (\(direction))",
                        date: model.clock.date(of: pass.time)
                    )
                }
                ForEach(landings) { landing in
                    CountdownRow(
                        title: "\(landing.track.name) lands at \(landing.runway)",
                        date: model.clock.date(of: landing.time)
                    )
                }
            }
        }
    }
}

private struct SkySection: View {
    let sky: SkyConditions
    @Environment(AppModel.self) private var model

    var body: some View {
        let units = model.settings.units
        Section("Sky") {
            ValueRow("Clouds above sea level", sky.cloudBase.map(units.text(length:)))
            ValueRow("Space Station", sky.spaceStationPass?.start.date.formatted(.dateTime.weekday().hour().minute()))
            if let track = sky.militaryAircraft {
                Button {
                    model.page = .aircraft(track.address)
                } label: {
                    LabeledContent("Nearest military aircraft") {
                        Text(verbatim: track.name)
                        Text(units.text(distance: sky.location.distance(to: track.position)))
                    }
                }
            }
        }
    }
}

/// The flight that the user follows, wherever it is.
private struct FollowedFlightRow: View {
    let flight: FollowedFlight
    @Environment(AppModel.self) private var model

    var body: some View {
        let track = flight.track
        Button {
            if let track {
                model.page = .aircraft(track.address)
            } else {
                // The flight can have another callsign, for example that of a partner of the airline.
                Task { await model.search(for: flight.name) }
            }
        } label: {
            LabeledContent {
                if let landing = flight.landing {
                    Text(verbatim: landing.runway)
                    CountdownText(date: model.clock.date(of: landing.time))
                } else if [.notReceived, .noConnection].contains(flight.status), let track {
                    Text(model.clock.date(of: track.timestamp), format: .relative(presentation: .named))
                }
            } label: {
                Text(verbatim: flight.name)
                Text(
                    verbatim: model.settings.units.text(
                        status: flight.status,
                        altitude: track?.altitude ?? .unknown,
                        speed: track?.groundSpeed ?? 0
                    )
                )
            }
        }
        .swipeActions {
            Button("Stop following", systemImage: "bell.slash", role: .destructive) {
                Task { await model.core.follower.stop() }
            }
        }
    }
}

struct NearbyFlightRow: View {
    let flight: NearbyFlight
    @Environment(AppModel.self) private var model

    var body: some View {
        let units = model.settings.units
        HStack {
            VStack(alignment: .leading) {
                HStack {
                    Text(flight.track.name).font(.headline)
                    if let rarity = flight.track.rarity(newTypes: Set(model.spottedToday.value.newTypes)) {
                        Text(rarity.name).font(.caption)
                    }
                }
                let texts = [flight.track.type.string, units.text(altitude: flight.altitude)].filter { !$0.isEmpty }
                Text(verbatim: texts.joined(separator: "  ")).font(.subheadline)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(verbatim: "\(units.text(distance: flight.distance)) \(flight.skyPosition.azimuth.compassText)")
                Text("\(flight.skyPosition.elevation.angleText) high").font(.subheadline)
            }
            .monospacedDigit()
        }
        .foregroundStyle(model.closestAircraft == flight.id ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary))
    }
}

private struct CountdownRow: View {
    let title: LocalizedStringResource
    let date: Date

    var body: some View {
        LabeledContent {
            CountdownText(date: date)
        } label: {
            Text(title)
        }
    }
}
