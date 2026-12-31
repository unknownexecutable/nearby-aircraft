import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

struct AirportScreen: View {
    let airport: Atlas.Airport
    @Environment(AppModel.self) private var model
    @State private var board = AirportBoard()
    @State private var runways: [Atlas.Airport.Runway] = []
    @State private var plan: AirportPlan?

    private var units: UnitSystem { model.settings.units }

    var body: some View {
        NavigationStack {
            List {
                if let plan, !plan.isEmpty { planView(plan) }
                if let weather = board.weather { WeatherSection(weather: weather, units: units) }
                traffic
                airportSection
                Section("Runways") {
                    ForEach(runways) { runway in
                        LabeledContent {
                            let size = [runway.length, runway.width].compactMap(\.self).map(units.text(length:))
                            Text(verbatim: size.joined(separator: " × "))
                        } label: {
                            Text(verbatim: runway.id)
                            if let surface = runway.surface.name { Text(surface) }
                            if !runway.isLighted { Text("No lights") }
                        }
                    }
                }
            }
            .navigationTitle(airport.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Show on the map", systemImage: "map") { model.showOnMap(airport) } }
        }
        .presentationDetents([.medium, .large])
        .foregroundTask {
            plan = AirportPlan(of: airport)
            runways = Atlas.bundled.runways(of: airport)
            for await board in model.core.airportBoard(of: airport) { self.board = board }
        }
    }

    /// What it shows is also in the lists below.
    private func planView(_ plan: AirportPlan) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let time = model.clock.timestamp(of: timeline.date)
            let wind = board.weather.flatMap { weather in
                weather.windSpeed.map { units.text(wind: $0, from: weather.windDirection) }
            }
            LineDrawingCanvas(drawing: plan.drawing(of: board, at: time, windText: wind), size: AirportPlan.size)
        }
        .accessibilityHidden(true)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color(.background))
    }

    @ViewBuilder
    private var traffic: some View {
        if board.coverage == .failing { Section("Traffic") { Label.noConnection } }
        if board.coverage == .complete || !board.isEmpty {
            flights
        } else if board.coverage == .loading {
            Section("Traffic") { ProgressView() }
        }
    }

    @ViewBuilder
    private var flights: some View {
        Section("Arrivals") {
            if board.arrivals.isEmpty { Text("No arrivals at the moment") }
            if !board.landingRunways.isEmpty {
                ValueRow("Runways in use", board.landingRunways.formatted(.list(type: .and)))
            }
            ForEach(board.arrivals) { arrival in
                row(for: arrival.track) {
                    Text(verbatim: arrival.runway)
                    CountdownText(date: model.clock.date(of: arrival.time))
                }
            }
        }
        Section("Departures") {
            if board.departures.isEmpty { Text("No departures seen yet") }
            ForEach(board.departures) { departure in
                row(for: departure.track) { Text(units.text(distance: departure.distance)) }
            }
        }
        Section { ValueRow("Aircraft on the ground", board.groundCount.formatted()) }
    }

    private var airportSection: some View {
        Section("Airport") {
            ValueRow("City", airport.city)
            ValueRow("Country", countryName(airport.country))
            ValueRow(
                "Codes",
                [airport.iata, airport.icao].filter { !$0.isEmpty }.map(\.string).formatted(.list(type: .and))
            )
            ValueRow("Elevation", units.text(length: airport.elevation))
        }
    }

    private func row(for track: Track, @ViewBuilder value: () -> some View) -> some View {
        Button {
            model.page = .aircraft(track.address)
        } label: {
            LabeledContent {
                HStack(content: value)
            } label: {
                HStack(spacing: 12) {
                    AircraftSymbolView(track: track)
                    Text(track.name)
                }
            }
        }
    }
}

private struct WeatherSection: View {
    let weather: WeatherReport
    let units: UnitSystem

    var body: some View {
        Section {
            ValueRow("Flight category", weather.flightCategory?.rawValue)
            ValueRow("Temperature", weather.temperature.map(units.text(celsius:)))
            ValueRow("Dew point", weather.dewPoint.map(units.text(celsius:)))
            ValueRow("Wind", weather.windSpeed.map { units.text(wind: $0, from: weather.windDirection) })
            ValueRow("Gusts", weather.gustSpeed.map(units.text(speed:)))
            ValueRow(
                "Visibility",
                weather.visibility.map { units.text(visibility: $0, isMinimum: weather.isVisibilityMinimum) }
            )
            ValueRow("Clouds above the airport", weather.ceiling.map(units.text(length:)))
            ValueRow("Pressure", weather.pressure.map(units.text(hectopascals:)))
            Text(verbatim: weather.text).font(.footnote).monospaced()
        } header: {
            Text("Weather")
        } footer: {
            if let date = weather.date { Text(date, format: .relative(presentation: .named)) }
        }
    }
}
