import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// A poster with every type. Those that the user has seen are engraved, and of the others there is only an outline.
struct CollectionScreen: View {
    @Environment(AppModel.self) private var model
    /// `nil` for all types.
    @State private var set: CollectionSet?
    /// Larger texts need larger figures, because their codes are part of the drawing.
    @ScaledMetric private var figureWidth = 68.0

    var body: some View {
        NavigationStack {
            ScrollView {
                if let collection = model.collection {
                    VStack(alignment: .leading, spacing: 32) {
                        CollectionHeader(collection: collection)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: figureWidth), spacing: 4)], spacing: 6) {
                            ForEach(collection.poster(of: set)) { section in
                                Section {
                                    ForEach(section.entries) { PosterButton(entry: $0) }
                                } header: {
                                    PosterTitle(section: section)
                                }
                            }
                        }
                        VisitorLinks(collection: collection)
                        Text(
                            """
                            With iCloud, your collection comes back when you install the app again. The photos on the cards \
                            do not.
                            """
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)
                    .padding(.bottom)
                }
            }
            .background(Color(.background))
            .safeAreaInset(edge: .bottom) {
                if let collection = model.collection { SetChooser(collection: collection, set: $set) }
            }
            .navigationTitle("Collection")
            .toolbar { NavigationLink("Log") { SpotterLogScreen() } }
        }
    }
}

/// How much of the poster has color, the points and the streak.
private struct CollectionHeader: View {
    let collection: CollectionOverview
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize = 58.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(collection.seenCount, format: .number)
                    .font(.system(size: numberSize, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText(value: Double(collection.seenCount)))
                Text("of \(collection.typeCount) seen").font(.title3).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            EveningStrip(fraction: Double(collection.seenCount) / Double(max(1, collection.typeCount)))
            HStack(spacing: 24) {
                Label {
                    Text("^[\(collection.points) point](inflect: true)")
                } icon: {
                    Image(systemName: "seal").foregroundStyle(Color(.flash))
                }
                Label {
                    Text("^[\(collection.streak) day](inflect: true) in a row")
                } icon: {
                    Image(systemName: "sun.horizon").foregroundStyle(Color(.evening(0.06)))
                }
            }
            .font(.subheadline)
            .monospacedDigit()
        }
        .animation(.snappy, value: collection.seenCount)
    }
}

/// A bar in the colors of the evening sky.
private struct EveningStrip: View {
    let fraction: Double

    var body: some View {
        let colors = stride(from: 0, through: 1, by: 0.125).map { Color(.evening($0)) }
        Capsule()
            .fill(.quaternary)
            .overlay {
                LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
                    .mask(alignment: .leading) {
                        // Even a single type is visible.
                        Capsule().scaleEffect(x: max(0.02, fraction), anchor: .leading)
                    }
                    .clipShape(.capsule)
            }
            .frame(height: 6)
            .accessibilityHidden(true)
    }
}

private struct PosterTitle: View {
    let section: CollectionOverview.PosterSection

    var body: some View {
        HStack {
            Text(section.family.name).font(.headline)
            Spacer()
            Text("\(section.seenCount) of \(section.entries.count)")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.top, 22)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct PosterButton: View {
    let entry: CollectionOverview.Entry
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        Button(action: open) {
            LineDrawingCanvas(drawing: PosterFigure(of: entry).drawing, size: PosterFigure.size)
        }
        .buttonStyle(.yielding)
        .contextMenu {
            Button("Open the card", systemImage: "rectangle.portrait", action: open)
        } preview: {
            CardPreview(entry: entry)
        }
        .scrollTransition { @Sendable [reducesMotion] content, phase in
            content.opacity(phase.isIdentity ? 1 : 0.2).scaleEffect(phase.isIdentity || reducesMotion ? 1 : 0.8)
        }
        .accessibilityLabel(entry.accessibilityLabel)
    }

    private func open() { model.page = .card(entry.id) }
}

/// The card above the menu. It is a view of its own because SwiftUI creates the preview together with every cell of the poster,
/// but only asks for its body when the user presses one.
private struct CardPreview: View {
    let entry: CollectionOverview.Entry
    @Environment(AppModel.self) private var model

    var body: some View {
        let card = CardView(entry, units: model.settings.units)
        card.overlay { if entry.state == .seen { card.light(tilt: 0.2) } }.frame(width: 280)
    }
}

/// Chooses what the poster shows. A swipe leads to the next set.
private struct SetChooser: View {
    let collection: CollectionOverview
    @Binding var set: CollectionSet?

    /// In the order of the menu.
    private var choices: [CollectionSet?] { [nil] + CollectionSet.allCases }

    var body: some View {
        let progress = collection.sets.first { $0.kind == set }
        let (seenCount, count) =
            progress.map { ($0.seenCount, $0.entries.count) } ?? (collection.seenCount, collection.typeCount)
        HStack(spacing: 0) {
            Button("Previous set", systemImage: "chevron.left") { move(by: -1) }.frame(width: 52, height: 52)
            Menu {
                Picker("Set", selection: $set.animation(.snappy)) {
                    Text("Everything").tag(CollectionSet?.none)
                    ForEach(CollectionSet.allCases) { Text($0.name).tag(Optional($0)) }
                }
            } label: {
                HStack(spacing: 12) {
                    ProgressRing(fraction: Double(seenCount) / Double(max(1, count))).frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Group { if let set { Text(set.name) } else { Text("Everything") } }.font(.headline)
                        Text(seenCount == count ? "All \(count) seen" : "\(seenCount) of \(count) seen")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            Button("Next set", systemImage: "chevron.right") { move(by: 1) }.frame(width: 52, height: 52)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { drag in
                if abs(drag.translation.width) > abs(drag.translation.height) {
                    move(by: drag.translation.width < 0 ? 1 : -1)
                }
            }
        )
        .padding(.horizontal)
        .padding(.bottom, 8)
        .sensoryFeedback(.selection, trigger: set)
    }

    private func move(by step: Int) {
        guard let index = choices.firstIndex(of: set) else { return }
        withAnimation(.snappy) { set = choices[(index + step + choices.count) % choices.count] }
    }
}

/// The airlines and countries whose aircraft have been here.
private struct VisitorLinks: View {
    let collection: CollectionOverview

    var body: some View {
        VStack(spacing: 0) {
            NavigationLink {
                VisitorScreen(title: "Airlines", visitors: collection.airlines) { AirlineLabel(code: $0) }
            } label: {
                CountRow(name: "Airlines", count: collection.airlines.count)
            }
            Divider()
            NavigationLink {
                VisitorScreen(title: "Countries", visitors: collection.countries) { CountryLabel(code: $0.string) }
            } label: {
                CountRow(name: "Countries", count: collection.countries.count)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct CountRow: View {
    let name: LocalizedStringKey
    let count: Int

    var body: some View {
        HStack {
            Text(name)
            Spacer()
            Text(count, format: .number).monospacedDigit().foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.vertical, 14)
        .contentShape(.rect)
    }
}

/// The airlines or countries whose aircraft have been here, and since when.
private struct VisitorScreen<VisitorLabel: View>: View {
    let title: LocalizedStringKey
    let visitors: [CollectionOverview.Visitor]
    @ViewBuilder let label: (ShortCode) -> VisitorLabel

    var body: some View {
        List {
            Section {
                ForEach(visitors) { visitor in
                    LabeledContent {
                        Text(visitor.date, format: .dateTime.month().day().year()).monospacedDigit()
                    } label: {
                        label(visitor.code)
                    }
                }
            } header: {
                Text("First time here").frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(.background))
        .navigationTitle(title)
    }
}

/// An airline, and how controllers call it.
private struct AirlineLabel: View {
    let code: ShortCode

    var body: some View {
        let airline = Atlas.bundled.airline(icao: code)
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: airline?.name ?? code.string)
            if let radioName = airline?.radioName {
                Text("On the radio: \(radioName)").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

private struct CountryLabel: View {
    /// The two-letter ISO code.
    let code: String

    var body: some View {
        HStack(spacing: 12) {
            if let flag = countryFlag(code) { Text(verbatim: flag).font(.title2).accessibilityHidden(true) }
            Text(verbatim: countryName(code) ?? code)
        }
    }
}

/// Gives way under the finger.
struct YieldingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.5), value: configuration.isPressed)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: configuration.isPressed) { _, isPressed in isPressed
            }
    }
}

extension ButtonStyle where Self == YieldingButtonStyle {
    static var yielding: YieldingButtonStyle { YieldingButtonStyle() }
}
