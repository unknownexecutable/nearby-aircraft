import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// Something that is worth telling right now. A tap opens it, and a flick to the top pushes it away.
struct AnnouncementView: View {
    let announcement: Announcement
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.4, bounce: 0.4)))
    private var offset: CGFloat = 0
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        Button {
            model.open(announcement)
        } label: {
            HStack(spacing: 14) {
                picture.accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(model.title(of: announcement)).font(.headline)
                    Text(model.detail(of: announcement)).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 22)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 30))
        .offset(y: offset)
        // The button would keep the finger for itself. A tap still belongs to it, because the finger hardly moves.
        .highPriorityGesture(
            DragGesture(minimumDistance: 8)
                .updating($offset) { drag, offset, _ in
                    let height = drag.translation.height
                    // It is attached to the top, so it hardly moves down.
                    offset = height < 0 ? height : height / 6
                }
                .onEnded { if $0.predictedEndTranslation.height < -50 { model.dismissAnnouncement() } }
        )
        .accessibilityAction(named: "Dismiss") { model.dismissAnnouncement() }
        .padding()
        .transition(reducesMotion ? AnyTransition.opacity : .move(edge: .top).combined(with: .opacity))
    }

    /// The aircraft, or where the user has to look.
    @ViewBuilder
    private var picture: some View {
        switch announcement {
        case .newTypes(let types):
            if let type = types.first { CardView(thumbnailOf: type, isSeen: false).frame(height: 64) }
        case .expectedView(let view):
            let dome = SkyDome(
                with: Atlas.bundled.aircraftType(view.track.type),
                azimuth: view.position.azimuth,
                elevation: view.position.elevation,
                heading: view.track.heading,
                in: .height(view.track.altitude)
            )
            LineDrawingCanvas(drawing: dome.drawing, size: SkyDome.size).frame(width: 64)
        case .event(let event): symbol(event.kind.symbolName, Color(.evening(0)))
        case .crossing(let crossing):
            switch crossing.body {
            case .sun: symbol("sun.max", Color(.evening(0)))
            case .moon: symbol("moon", Color(.flash))
            }
        case .handoff(let incoming):
            if let aircraft = AircraftSymbol(of: incoming.handoff.type, heading: 45, in: .flash) {
                LineDrawingCanvas(drawing: aircraft.drawing, size: AircraftSymbol.size).frame(width: 44)
            } else {
                symbol("person.2", Color(.flash))
            }
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.title2).foregroundStyle(color).frame(minWidth: 40)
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
