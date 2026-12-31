import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

struct FlightDetailsScreen: View {
    let address: AircraftAddress
    @Environment(AppModel.self) private var model
    @State private var details: FlightDetails?
    @State private var sky: SkyConditions?
    @State private var recipients: [FriendsModel.Recipient] = []
    @State private var lastMeeting: Date?

    private var units: UnitSystem { model.settings.units }

    var body: some View {
        NavigationStack {
            // The aircraft moves all the time.
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let time = model.clock.timestamp(of: timeline.date)
                List {
                    if let details, let track = details.track {
                        FlightHeader(
                            track: track,
                            details: details,
                            flight: model.ownScene?.nearbyFlight(address, at: time),
                            lastMeeting: lastMeeting
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        // The glass of the sheet is behind the sections.
                        Group { sections(track, details, at: time) }.listRowBackground(Color.primary.opacity(0.07))
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .overlay { if details?.track == nil { placeholder } }
            .navigationTitle(details?.track?.name ?? address.digits.uppercased())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { followButton }
        }
        .showsEntity(AircraftEntity.self, address.description)
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .foregroundTask {
            for await details in model.core.flightDetails(of: address) { self.details = details }
        }
        .foregroundTask { for await conditions in model.core.skyConditions() { sky = conditions } }
        .task { lastMeeting = await model.core.lastSighting(of: address) }
        .foregroundTask {
            repeat {
                recipients = await model.friends.recipients(of: address)
            } while (try? await Task.sleep(for: .seconds(30))) != nil
        }
    }

    @ViewBuilder
    private func sections(_ track: Track, _ details: FlightDetails, at time: Timestamp) -> some View {
        surroundings(at: time)
        if !recipients.isEmpty { HandoffSection(aircraft: address, recipients: recipients) }
        switch details.route {
        case .loading: Section("Route") { ProgressView() }
        case .unavailable: Section("Route") { Text("Not available at the moment") }
        // The header shows it.
        case .found, .notApplicable, .notFound, .implausible: EmptyView()
        }
        if details.history.count > 1 { HistorySection(history: details.history, clock: model.clock, units: units) }
        AircraftSection(track: track, details: details)
        PositionSection(track: track, reception: details.reception, time: time, units: units)
        if let air = model.upperAir.value, air.isKnown(at: track.position), let altitude = track.altitude.feet {
            AirSection(
                air: air,
                altitude: altitude,
                // The wind that the aircraft has measured itself is below.
                wind: details.instruments?.windSpeed == nil ? air.wind(at: altitude) : nil,
                units: units
            )
        }
        if let instruments = details.instruments {
            InstrumentSections(instruments: instruments, heading: track.heading, units: units)
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        switch details?.reception {
        case .notReceived:
            ContentUnavailableView {
                Label.notReceived
            } description: {
                Text("The aircraft has landed or is out of range.")
            }
        case .noConnection: ContentUnavailableView { Label.noConnection }
        case .unknown, .received, nil: ProgressView()
        }
    }

    @ViewBuilder
    private var followButton: some View {
        if let track = details?.track {
            // One button for both, so that one symbol turns into the other.
            let isFollowed = model.isFollowing(track.address)
            Button(isFollowed ? "Stop following" : "Follow", systemImage: isFollowed ? "bell.slash" : "bell") {
                Task { if isFollowed { await model.stopFollowing() } else { await model.follow(track.address) } }
            }
            .contentTransition(.symbolEffect(.replace))
            .sensoryFeedback(.success, trigger: isFollowed) { _, isFollowed in isFollowed }
        }
    }

    @ViewBuilder
    private func surroundings(at time: Timestamp) -> some View {
        if let flight = model.ownScene?.nearbyFlight(address, at: time) {
            let position = flight.skyPosition
            Section("In the sky") {
                HStack(spacing: 16) {
                    let dome = SkyDome(
                        with: Atlas.bundled.aircraftType(flight.track.type),
                        azimuth: position.azimuth,
                        elevation: position.elevation,
                        heading: flight.track.heading,
                        in: model.closestAircraft == address ? .highlight : .height(flight.altitude)
                    )
                    LineDrawingCanvas(drawing: dome.drawing, size: SkyDome.size)
                        .frame(width: 132)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(position.azimuth.compassText).font(.title2.weight(.semibold))
                        Text("\(position.elevation.angleText) above the horizon")
                        let delay = Duration.seconds(position.soundDelay).formatted(.units(width: .wide))
                        Text("You hear it \(delay) later").foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                if model.isInView(address, at: time) {
                    HStack {
                        Button("Find it", systemImage: "viewfinder") { model.openSight(for: address) }
                            .buttonStyle(.bordered)
                        SightingButton(address: address, isProminent: true)
                    }
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                } else if position.elevation > 1 {
                    Button("Find it in the sky", systemImage: "viewfinder") { model.openSight(for: address) }
                }
                if let contact = model.visualContact(with: flight, at: time, in: sky) {
                    let visibility: LocalizedStringResource =
                        !contact.isWeatherKnown
                        ? "Yes, if the sky is clear" : contact.isDark ? "Yes, its lights" : "Yes"
                    ValueRow("Visible", String(localized: contact.obstacle?.name ?? visibility))
                    ValueRow("Size", "\(contact.size.formatted(.percent.precision(.fractionLength(0)))) of the Moon")
                }
            }
        }
    }
}

private struct PositionSection: View {
    let track: Track
    let reception: FlightDetails.Reception
    let time: Timestamp
    let units: UnitSystem

    var body: some View {
        Section("Position") {
            switch reception {
            case .notReceived: Label.notReceived
            case .noConnection: Label.noConnection
            case .unknown, .received: EmptyView()
            }
            if track.isReceivedByUser(at: time) { ValueRow("Received by", String(localized: "Your receiver")) }
            ValueRow("Vertical rate", units.text(verticalRate: track.verticalRate))
            ValueRow("Heading", track.heading?.headingText)
            ValueRow("Transponder code", track.squawk?.description)
        }
    }
}

/// The air through which the aircraft flies, as far as it is known.
private struct AirSection: View {
    let air: UpperAir
    let altitude: Feet
    let wind: UpperAir.Wind?
    let units: UnitSystem

    var body: some View {
        if UpperAir.altitudes.contains(altitude) {
            Section("Air at this altitude") {
                ValueRow("Contrail", String(localized: air.contrail(at: altitude).name))
                ValueRow("Temperature", units.text(celsius: air.temperature(at: altitude)))
                ValueRow("Wind", wind.map(units.text(wind:)))
            }
        }
    }
}

private struct AircraftSection: View {
    let track: Track
    let details: FlightDetails

    var body: some View {
        Section("Aircraft") {
            ValueRow("Flight number", details.flightNumber)
            if track.callsign.isAirlineCallsign { ValueRow("On the radio", track.callsign.spokenCallsign) }
            ValueRow("Airline", details.airline?.name)
            ValueRow("Operator", track.details?.operator)
            ValueRow("Type", track.type.string)
            ValueRow("Model", track.details?.model)
            ValueRow("Year of manufacture", track.details?.year)
            ValueRow("Registration", track.registration.string)
            ValueRow("Registered in", details.country.flatMap(countryName))
            ValueRow("Address", track.address.digits.uppercased())
        }
    }
}
