import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// What is worth looking up for today, and everything that is in the sky above the user.
struct TodayScreen: View {
    @Environment(AppModel.self) private var model
    @State private var sky: SkyConditions?
    @State private var dial = SunDial()

    var body: some View {
        NavigationStack {
            // The aircraft move all the time. The countdowns run by themselves.
            TimelineView(.periodic(from: .now, by: 5)) { timeline in
                let day = model.isVisitingFriend ? nil : model.dayLight(on: timeline.date)
                List {
                    if let day {
                        SkyHeader(day: day, dial: dial)
                            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 8, trailing: 4))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    Group {
                        if model.isVisitingFriend { Label("This is the sky above a friend.", systemImage: "shareplay") }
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
                        case .loading, .noConnection, .locationDenied:
                            SurroundingsPlaceholder(surroundings: model.surroundings)
                        }
                    }
                    // The sky is behind the sections.
                    .listRowBackground(Color(.background).opacity(0.58))
                }
                .scrollContentBackground(.hidden)
                .background { SkyBackdrop(day: day, dial: dial) }
            }
            .safeAreaInset(edge: .bottom) {
                if model.isLocationApproximate {
                    Text("The app only knows your approximate location. Distances and directions can be wrong.")
                        .font(.footnote)
                        .padding()
                        .glassEffect()
                }
            }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("What was that?", systemImage: "ear") { model.page = .sounds }
                        .disabled(model.isVisitingFriend)
                }
                ToolbarItem { Button("Alerts", systemImage: "bell") { model.page = .alerts } }
                ToolbarItem { Button("Settings", systemImage: "gear") { model.page = .settings } }
            }
            .foregroundTask { for await conditions in model.core.skyConditions() { sky = conditions } }
        }
    }

    @ViewBuilder
    private func contents(of scene: SkyScene, at time: Timestamp) -> some View {
        IncomingHandoffSection()
        TargetSection(time: time)
        ExpectedSection(time: time)
        if model.isDayPictureAvailable {
            Button("Picture of the day", systemImage: "photo") { model.page = .dayPicture }
        }
        if model.upperAir.value != nil {
            Button("Upper air and contrails", systemImage: "wind") { model.page = .upperAir }
        }
        if let events = model.nearbyEvents, !events.current.isEmpty || !events.past.isEmpty {
            EventSection(events: events)
        }
        countdowns(in: scene, after: time)
        if let sky { SkySection(sky: sky) }
        let flights = scene.nearbyFlights(at: time)
        Section("Aircraft") {
            if flights.isEmpty { Text("No aircraft within \(model.settings.units.text(distance: scene.area.radius))") }
            ForEach(flights) { flight in
                HStack {
                    Button {
                        model.page = .aircraft(flight.id)
                    } label: {
                        NearbyFlightRow(flight: flight)
                    }
                    if model.isInView(flight.id, at: time) { SightingButton(address: flight.id).labelStyle(.iconOnly) }
                }
                // Otherwise, a tap on the row would press both buttons.
                .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private func countdowns(in scene: SkyScene, after time: Timestamp) -> some View {
        let passes = scene.overheadPasses.filter { $0.time > time }
        let landings = scene.landings.filter { $0.time > time }
        let crossings = model.celestialCrossings(in: scene, after: time)
        if !passes.isEmpty || !landings.isEmpty || !crossings.isEmpty {
            Section("Soon") {
                ForEach(crossings) { crossing in
                    CountdownRow(
                        title: "\(crossing.track.name) crosses the \(String(localized: crossing.body.name))",
                        date: model.clock.date(of: crossing.time)
                    )
                    if crossing.body == .sun { Text.sunWarning.font(.footnote).foregroundStyle(.secondary) }
                }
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
                Task { await model.stopFollowing() }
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
        .foregroundStyle(model.closestAircraft == flight.id ? Color(.highlight) : .primary)
    }
}

/// The three targets of the day, and when the user can reach them.
private struct TargetSection: View {
    let time: Timestamp
    @Environment(AppModel.self) private var model

    var body: some View {
        let targets = model.dailyTargets.value
        if !targets.isEmpty {
            Section("Goals for today") {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(targets) { target in
                        VStack {
                            CardView(target, units: model.settings.units)
                            status(of: target).font(.caption).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func status(of target: DailyTarget) -> some View {
        if let solution = target.solution {
            Label(solution, systemImage: "checkmark")
        } else if let view = model.upcomingView(for: target, after: time) {
            let direction = view.position.azimuth.compassText
            if view.time > time {
                Text("\(view.timeText(model.clock)), \(direction)")
            } else {
                Text("In view, \(direction)").foregroundStyle(.tint)
            }
        } else {
            Text("^[\(target.difficulty.points) point](inflect: true)").foregroundStyle(.secondary)
        }
    }
}

/// Aircraft of types that the user has not seen yet, before they come into view.
private struct ExpectedSection: View {
    let time: Timestamp
    @Environment(AppModel.self) private var model

    var body: some View {
        let views = model.expectedNewTypes(after: time)
        if !views.isEmpty {
            Section("New types on their way") {
                ForEach(views) { view in
                    Button {
                        model.page = .card(view.track.type)
                    } label: {
                        LabeledContent {
                            Text("\(view.timeText(model.clock)), \(view.position.azimuth.compassText)")
                                .monospacedDigit()
                        } label: {
                            Text(view.track.typeName)
                            Text(view.track.name)
                        }
                    }
                }
            }
        }
    }
}
