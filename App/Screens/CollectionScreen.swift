import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The cards of all types that the user has found, and what is missing.
struct CollectionScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                if let collection = model.collection {
                    VStack(alignment: .leading, spacing: 32) {
                        HStack {
                            NumberLabel(number: collection.points, title: "Points")
                            NumberLabel(number: collection.entries.count, title: "Types")
                            NumberLabel(number: collection.seenCount, title: "Seen")
                            NumberLabel(number: collection.streak, title: "Streak")
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Sets").font(.headline)
                            ForEach(collection.sets) { set in
                                NavigationLink(value: set.kind) {
                                    CountRow(
                                        name: Text(set.kind.name),
                                        count: Text("\(set.foundCount) of \(set.entries.count)"),
                                        isComplete: set.isComplete
                                    )
                                }
                            }
                            NavigationLink {
                                VisitorScreen(title: "Airlines", visitors: collection.airlines) { code in
                                    Atlas.bundled.airline(icao: code)?.name
                                }
                            } label: {
                                CountRow(
                                    name: Text("Airlines"),
                                    count: Text(collection.airlines.count, format: .number)
                                )
                            }
                            NavigationLink {
                                VisitorScreen(title: "Countries", visitors: collection.countries) {
                                    countryName($0.string)
                                }
                            } label: {
                                CountRow(
                                    name: Text("Countries"),
                                    count: Text(collection.countries.count, format: .number)
                                )
                            }
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading) {
                            Text("Cards").font(.headline)
                            if collection.entries.isEmpty {
                                Text("Every type that comes near you gets a card.").foregroundStyle(.secondary)
                            }
                            CardGrid(entries: collection.entries)
                        }
                        Text(
                            """
                            With iCloud, your collection comes back when you install the app again. The photos on the cards \
                            do not.
                            """
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .padding()
                }
            }
            .background(Color(.background))
            .navigationTitle("Collection")
            .navigationDestination(for: CollectionSet.self) { SetScreen(kind: $0) }
            .toolbar { NavigationLink("Log") { SpotterLogScreen() } }
        }
    }
}

private struct NumberLabel: View {
    let number: Int
    let title: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading) {
            Text(number, format: .number).font(.title2)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct CountRow: View {
    let name: Text
    let count: Text
    var isComplete = false

    var body: some View {
        HStack {
            name
            Spacer()
            if isComplete { Image(systemName: "checkmark") }
            count.foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 12)
        .contentShape(.rect)
    }
}

private struct SetScreen: View {
    let kind: CollectionSet
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            if let set = model.collection?.sets.first(where: { $0.kind == kind }) {
                CardGrid(entries: set.entries).padding()
            }
        }
        .background(Color(.background))
        .navigationTitle(Text(kind.name))
    }
}

private struct CardGrid: View {
    let entries: [CollectionOverview.Entry]
    @Environment(AppModel.self) private var model

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
            ForEach(entries) { entry in
                Button {
                    model.page = .card(entry.id)
                } label: {
                    CardView(thumbnailOf: entry)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The airlines or countries whose aircraft have been here.
private struct VisitorScreen: View {
    let title: LocalizedStringKey
    let visitors: [CollectionOverview.Visitor]
    /// Returns `nil` if the code has no name.
    let name: (ShortCode) -> String?

    var body: some View {
        List(visitors) { visitor in
            LabeledContent(
                name(visitor.code) ?? visitor.code.string,
                value: visitor.date.formatted(date: .abbreviated, time: .omitted)
            )
        }
        .navigationTitle(title)
    }
}
