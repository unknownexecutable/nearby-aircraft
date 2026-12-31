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
            PageButton("Picture of the day", systemImage: "photo", [.evening(0), .evening(0.6), .evening(1)]) {
                model.page = .dayPicture
            }
        }
        if model.upperAir.value != nil {
            PageButton("Upper air and contrails", systemImage: "wind", [.flash, .evening(1)]) { model.page = .upperAir }
        }
        if let events = model.nearbyEvents, !events.current.isEmpty || !events.past.isEmpty {
            EventSection(events: events)
        }
        countdowns(in: scene, after: time)
        if let sky { SkySection(sky: sky, date: model.clock.date(of: time)) }
        let flights = scene.nearbyFlights(at: time)
        Section("Aircraft") {
            if flights.isEmpty { Text("No aircraft within \(model.settings.units.text(limit: scene.area.radius))") }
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
                    SoonRow(
                        track: crossing.track,
                        title: "\(crossing.track.name) crosses the \(String(localized: crossing.body.name))",
                        date: model.clock.date(of: crossing.time)
                    )
                    if crossing.body == .sun { Text.sunWarning.font(.footnote).foregroundStyle(.secondary) }
                }
                ForEach(passes) { pass in
                    let direction = pass.position.bearing.compassText
                    SoonRow(
                        track: pass.track,
                        title: "\(pass.track.name) passes overhead (\(direction))",
                        date: model.clock.date(of: pass.time)
                    )
                }
                ForEach(landings) { landing in
                    SoonRow(
                        track: landing.track,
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
    let date: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        let units = model.settings.units
        Section("Sky") {
            ValueRow("Clouds above sea level", sky.cloudBase.map(units.text(length:)))
            if let pass = sky.spaceStationPass {
                Button {
                    model.page = .spaceStation
                } label: {
                    LabeledContent("Space Station") {
                        if (pass.start.date...pass.end.date).contains(date) {
                            Text("Look up now").foregroundStyle(Color(.flash))
                        } else {
                            Text(pass.start.date, format: .dateTime.weekday().month().day().hour().minute())
                        }
                    }
                }
                // The page is about the sky above the user.
                .disabled(model.isVisitingFriend)
            }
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

/// Opens a page with a picture. The symbol has the colors of that picture.
private struct PageButton: View {
    private let title: LocalizedStringKey
    private let systemImage: String
    private let colors: [LineDrawing.Color]
    private let action: @MainActor () -> Void

    init(
        _ title: LocalizedStringKey,
        systemImage: String,
        _ colors: [LineDrawing.Color],
        action: @escaping @MainActor () -> Void
    ) {
        (self.title, self.systemImage, self.colors, self.action) = (title, systemImage, colors, action)
    }

    var body: some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(
                        LinearGradient(colors: colors.map { Color($0) }, startPoint: .bottom, endPoint: .top)
                    )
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
                HStack(spacing: 12) {
                    if let track { AircraftSymbolView(track: track) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: flight.name).font(.headline)
                        Text(
                            verbatim: model.settings.units.text(
                                status: flight.status,
                                altitude: track?.altitude ?? .unknown,
                                speed: track?.groundSpeed ?? 0
                            )
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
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
        HStack(spacing: 12) {
            AircraftSymbolView(track: flight.track, altitude: flight.altitude)
            VStack(alignment: .leading) {
                HStack {
                    Text(flight.track.name).font(.headline)
                    if let rarity = flight.track.rarity(newTypes: Set(model.spottedToday.value.newTypes)) {
                        Text(rarity.name).font(.caption).foregroundStyle(Color(.evening(0.06)))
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
                        let view = model.upcomingView(for: target, after: time)
                        let page = target.page(view)
                        Button {
                            model.page = page
                        } label: {
                            VStack {
                                CardView(target, units: model.settings.units)
                                status(of: target, view).font(.caption).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.yielding)
                        .disabled(page == nil)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func status(of target: DailyTarget, _ view: UpcomingView?) -> some View {
        if let solution = target.solution {
            Label(solution, systemImage: "checkmark")
        } else if let view {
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
                            HStack(spacing: 12) {
                                AircraftSymbolView(track: view.track)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(view.track.typeName).font(.headline)
                                    Text(view.track.name).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
