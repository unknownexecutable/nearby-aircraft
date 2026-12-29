import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// Finds flights, aircraft, airlines, airports and cities.
struct SearchScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var search = model.search
        NavigationStack {
            List {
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
            .overlay { if search.hasNoResults { ContentUnavailableView.search(text: search.text) } }
            .navigationTitle("Search")
        }
        .searchable(text: $search.text, prompt: "Flight, registration, airline or airport")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { Task { await search.searchWorldwide() } }
    }
}

private struct SearchResultRow: View {
    let result: SearchResult
    @Environment(AppModel.self) private var model

    var body: some View {
        switch result {
        case .aircraft(let track): row(track.name, details: track.type.string, systemImage: "airplane")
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
