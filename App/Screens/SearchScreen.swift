import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// Finds flights, aircraft, airlines, airports and cities.
struct SearchScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var search = model.search
        NavigationStack {
            // The holders of the records change slowly.
            TimelineView(.periodic(from: .now, by: 5)) { timeline in
                List {
                    if search.text.isEmpty { SkyRecordsSection(date: timeline.date) }
                    switch search.worldwideSearch {
                    case .idle: EmptyView()
                    case .running: Section("Worldwide") { ProgressView() }
                    case .finished(let tracks):
                        if !tracks.isEmpty {
                            Section("Worldwide") { ForEach(tracks) { SearchResultRow(result: .aircraft($0)) } }
                        }
                    case .failed:
                        Section("Worldwide") {
                            Label.noConnection
                        }
                    }
                    Section { ForEach(search.results) { SearchResultRow(result: $0) } }
                }
            }
            .overlay { if search.hasNoResults { ContentUnavailableView.search(text: search.text) } }
            .navigationTitle("Search")
        }
        .searchable(text: $search.text, prompt: "Flight, registration, airline or airport")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { Task { await search.searchWorldwide() } }
    }
}

/// What stands out in the sky at the moment, as long as the user has not typed anything.
private struct SkyRecordsSection: View {
    let date: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        let time = model.clock.timestamp(of: date)
        let records = model.ownScene.map { SkyRecords(in: $0, at: time).records } ?? []
        if !records.isEmpty {
            Section("Above you at the moment") {
                ForEach(records) { record in
                    Button {
                        model.page = .aircraft(record.flight.id)
                    } label: {
                        SkyRecordRow(record: record, units: model.settings.units)
                    }
                }
            }
        }
    }
}

private struct SkyRecordRow: View {
    let record: SkyRecords.Record
    let units: UnitSystem

    var body: some View {
        let track = record.flight.track
        LabeledContent {
            Text(value).monospacedDigit().contentTransition(.numericText())
        } label: {
            HStack(spacing: 12) {
                AircraftSymbolView(track: track, altitude: record.flight.altitude)
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.kind.name).font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: track.typeName).font(.headline)
                }
            }
        }
        .animation(.snappy, value: value)
    }

    private var value: String {
        let track = record.flight.track
        return switch record.kind {
        case .rarest: String(localized: (Atlas.bundled.aircraftType(track.type)?.scarcity ?? .rare).name)
        case .oldest: String(localized: "Built in \(track.details?.year ?? "")")
        case .highest: units.text(altitude: record.flight.altitude)
        case .fastest: units.text(speed: track.groundSpeed)
        }
    }
}

private struct SearchResultRow: View {
    let result: SearchResult
    @Environment(AppModel.self) private var model

    var body: some View {
        switch result {
        case .aircraft(let track):
            Button {
                model.open(result)
            } label: {
                LabeledContent {
                    Text(verbatim: track.type.string)
                } label: {
                    HStack(spacing: 12) {
                        AircraftSymbolView(track: track)
                        Text(track.name)
                    }
                }
            }
        case .airport(let airport):
            row(airport.name, details: airport.code.string, systemImage: "airplane.departure")
        case .airline(let airline, let count):
            row(airline.name, details: count.formatted(), systemImage: "building.2")
        case .type(let type, let name, let count):
            row(name.isEmpty ? type.string : name, details: count.formatted(), systemImage: "airplane.circle")
        case .city(let city): row(city.name, details: city.country, systemImage: "mappin")
        }
    }

    private func row(_ title: String, details: String, systemImage: String) -> some View {
        Button {
            model.open(result)
        } label: {
            LabeledContent {
                Text(verbatim: details)
            } label: {
                Label(title, systemImage: systemImage)
            }
        }
    }
}
