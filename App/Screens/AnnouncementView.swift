import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

struct AnnouncementView: View {
    let announcement: Announcement
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.open(announcement)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbolName)
                VStack(alignment: .leading) {
                    Text(model.title(of: announcement)).font(.headline)
                    Text(model.detail(of: announcement)).font(.subheadline)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive())
        .padding()
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var symbolName: String {
        switch announcement {
        case .newTypes: "square.grid.2x2"
        case .expectedView: "eye"
        case .event(let event): event.kind.symbolName
        case .crossing(let crossing): crossing.body == .sun ? "sun.max" : "moon"
        case .handoff: "person.2"
        }
    }
}

extension AppModel {
    func title(of announcement: Announcement) -> LocalizedStringResource {
        switch announcement {
        case .newTypes(let types): "^[\(types.count) new type](inflect: true) in your collection"
        case .expectedView(let view): "\(view.track.typeName) on its way"
        case .event(let event): event.name
        case .crossing(let crossing): "\(crossing.track.name) crosses the \(String(localized: crossing.body.name))"
        case .handoff(let incoming): "\(incoming.handoff.typeName) from \(incoming.sender.name)"
        }
    }

    func detail(of announcement: Announcement) -> LocalizedStringResource {
        switch announcement {
        case .newTypes(let types): "\(types.prefix(3).map(\.name).formatted(.list(type: .and)))"
        case .expectedView(let view):
            "In view at \(view.timeText(clock)), look \(view.position.azimuth.directionName)"
        case .event(let event): eventDetail(event)
        case .crossing(let crossing): crossingDetail(crossing)
        case .handoff(let incoming):
            "In view at \(incoming.handoff.timeText), look \(incoming.handoff.azimuth.directionName)"
        }
    }

    private func crossingDetail(_ crossing: CelestialCrossing) -> LocalizedStringResource {
        let time = clock.date(of: crossing.time).formatted(date: .omitted, time: .standard)
        let position = crossing.bodyPosition
        return switch crossing.body {
        case .sun: "At \(time). Only through a solar filter. Never look at the sun."
        case .moon: "At \(time), look \(position.azimuth.directionName), \(position.elevation.angleText) up"
        }
    }

    private func eventDetail(_ event: SkyEvent) -> LocalizedStringResource {
        let names = event.aircraft.prefix(3).map(\.name).formatted(.list(type: .and))
        guard let place = nearbyEvents?.place(of: event) else { return "\(names)" }
        return "\(names), \(settings.units.text(distance: place.distance)) \(place.direction.compassText)"
    }
}

extension UpcomingView {
    /// The time of day at which the aircraft comes into view.
    func timeText(_ clock: CoreClock) -> String {
        clock.date(of: time).formatted(date: .omitted, time: .shortened)
    }
}
