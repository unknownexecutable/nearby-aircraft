import Charts
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

struct FlightDetailsScreen: View {
    let address: AircraftAddress
    @Environment(AppModel.self) private var model
    @State private var details: FlightDetails?

    private var units: UnitSystem { model.settings.units }

    var body: some View {
        NavigationStack {
            // The aircraft moves all the time.
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                List {
                    if let details, let track = details.track {
                        RouteSection(route: details.route, clock: model.clock, units: units)
                        surroundings(at: model.clock.timestamp(of: timeline.date))
                        PositionSection(track: track, reception: details.reception, units: units)
                        AircraftSection(track: track, details: details)
                        if let instruments = details.instruments {
                            InstrumentSections(instruments: instruments, heading: track.heading, units: units)
                        }
                        if details.history.count > 1 {
                            HistorySections(history: details.history, clock: model.clock, units: units)
                        }
                    }
                }
            }
            .overlay { if details?.track == nil { placeholder } }
            .navigationTitle(details?.track?.name ?? address.digits.uppercased())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { followButton }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .foregroundTask {
            for await details in model.core.flightDetails(of: address) { self.details = details }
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
            if model.isFollowing(address) {
                Button("Stop following", systemImage: "bell.slash") { Task { await model.core.follower.stop() } }
            } else {
                Button("Follow", systemImage: "bell") { Task { await model.core.follower.follow(track) } }
            }
        }
    }

    @ViewBuilder
    private func surroundings(at time: Timestamp) -> some View {
        if let flight = model.scene.value?.nearbyFlight(address, at: time) {
            let position = flight.skyPosition
            Section("In the sky") {
                ValueRow("Distance", units.text(distance: flight.distance))
                ValueRow("Direction", position.azimuth.compassText)
                ValueRow("Above the horizon", position.elevation.angleText)
                ValueRow("Sound arrives after", Duration.seconds(position.soundDelay).formatted(.units(width: .wide)))
            }
        }
    }
}

private struct RouteSection: View {
    let route: FlightDetails.Route
    let clock: CoreClock
    let units: UnitSystem

    var body: some View {
        switch route {
        case .notApplicable, .notFound, .implausible: EmptyView()
        case .loading: Section("Route") { ProgressView() }
        case .unavailable: Section("Route") { Text("Not available at the moment") }
        case .found(_, let leg):
            Section("Route") {
                ValueRow("From", "\(leg.origin.city) (\(leg.origin.code))")
                ValueRow("To", "\(leg.destination.city) (\(leg.destination.code))")
                ProgressView(value: leg.progress)
                ValueRow("Remaining", units.text(distance: leg.remainingDistance))
                ValueRow(
                    "Estimated arrival, your time",
                    leg.arrivalTime.map { clock.date(of: $0).formatted(date: .omitted, time: .shortened) }
                )
            }
        }
    }
}

private struct PositionSection: View {
    let track: Track
    let reception: FlightDetails.Reception
    let units: UnitSystem

    var body: some View {
        Section("Position") {
            switch reception {
            case .notReceived: Label.notReceived
            case .noConnection: Label.noConnection
            case .unknown, .received: EmptyView()
            }
            ValueRow("Altitude", units.text(altitude: track.altitude))
            ValueRow("Speed", units.text(speed: track.groundSpeed))
            ValueRow("Vertical rate", units.text(verticalRate: track.verticalRate))
            ValueRow("Direction", track.heading?.headingText)
            ValueRow("Transponder code", track.squawk?.description)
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

private struct HistorySections: View {
    let history: [HistoryPoint]
    let clock: CoreClock
    let units: UnitSystem

    private struct ChartPoint: Identifiable {
        let date: Date
        let value: Double

        var id: Date { date }
    }

    var body: some View {
        chart("Altitude in the last half hour") { point in
            point.altitude.isGround ? 0 : point.altitude.feet.map { units.length($0).value }
        }
        chart("Speed in the last half hour") { units.speed($0.groundSpeed).value }
    }

    /// - Parameter value: Returns `nil` for a point without a known value.
    private func chart(_ title: LocalizedStringKey, value: (HistoryPoint) -> Double?) -> some View {
        let points = history.compactMap { point in
            value(point).map { ChartPoint(date: clock.date(of: point.timestamp), value: $0) }
        }
        return Section(title) {
            Chart(points) { point in
                LineMark(x: .value("Time", point.date), y: .value("Value", point.value))
            }
            .frame(height: 120)
        }
    }
}
