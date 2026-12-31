import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The next events, for the list of the surroundings.
struct EventSection: View {
    let events: EventList

    private static let maximumCount = 3

    var body: some View {
        Section("Events") {
            ForEach(events.current.prefix(Self.maximumCount)) { EventRow(event: $0, place: events.place(of: $0)) }
            NavigationLink("All events") { EventsScreen() }
        }
    }
}

/// Everything that has been noticed around the user.
private struct EventsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if let events = model.nearbyEvents {
                if !events.current.isEmpty { section("Now", events.current, in: events) }
                if !events.past.isEmpty { section("Earlier", events.past, in: events) }
            }
        }
        .navigationTitle("Events")
    }

    private func section(_ title: LocalizedStringKey, _ list: [SkyEvent], in events: EventList) -> some View {
        Section(title) { ForEach(list) { EventRow(event: $0, place: events.place(of: $0)) } }
    }
}

private struct EventRow: View {
    let event: SkyEvent
    let place: EventPlace
    @Environment(AppModel.self) private var model

    @State private var picture: EventPicture?

    var body: some View {
        Button {
            model.showOnMap(event)
        } label: {
            HStack(spacing: 14) {
                Group {
                    if let picture {
                        LineDrawingCanvas(drawing: picture.drawing, size: EventPicture.size)
                    } else {
                        Image(systemName: event.kind.symbolName).font(.title2).foregroundStyle(Color(.evening(0.06)))
                    }
                }
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.name).font(.headline)
                    Text(verbatim: participants).font(.subheadline)
                    Text(verbatim: whereabouts).font(.subheadline).foregroundStyle(.secondary)
                    Group {
                        if event.isOver {
                            Text(event.start...event.end)
                        } else {
                            Text("For \(Text(event.start, style: .relative))")
                        }
                    }
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(event.isOver ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(.evening(0.06))))
                }
            }
        }
        .task(id: event.isOver) {
            while !Task.isCancelled {
                picture = await model.picture(of: event)
                guard !event.isOver, (try? await Task.sleep(for: .seconds(10))) != nil else { return }
            }
        }
    }

    /// Such as `N665PD (LAPD AIR SUPPORT DIVISION), N951LB (R44)`.
    private var participants: String {
        let names = event.aircraft.prefix(4).map { aircraft in
            let detail = aircraft.operator.isEmpty ? aircraft.type.string : aircraft.operator
            return detail.isEmpty ? aircraft.name : "\(aircraft.name) (\(detail))"
        }
        let list = names.formatted(.list(type: .and))
        return event.runway.map { String(localized: "\(list), runway \($0)") } ?? list
    }

    /// Such as `3.2 mi NE, near Glendale`.
    private var whereabouts: String {
        let distance = "\(model.settings.units.text(distance: place.distance)) \(place.direction.compassText)"
        return place.city.map { String(localized: "\(distance), near \($0)") } ?? distance
    }
}
