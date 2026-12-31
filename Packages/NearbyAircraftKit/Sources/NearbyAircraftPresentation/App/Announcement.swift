import NearbyAircraftCore

/// Something that is worth telling the user at once.
public enum Announcement: Sendable, Identifiable {
    /// The first aircraft of these types have come into the area around the user. The rarest one is first.
    case newTypes([AircraftType])
    /// An aircraft of a rare type that the user has not seen yet will come into view.
    case expectedView(UpcomingView)
    case event(SkyEvent)
    case crossing(CelestialCrossing)
    case handoff(FriendsModel.IncomingHandoff)

    public var id: String {
        switch self {
        case .newTypes(let types): "types " + types.map(\.code.string).joined(separator: " ")
        case .expectedView(let view): "view \(view.track.type)"
        case .event(let event): "event \(event.id)"
        case .crossing(let crossing): "crossing \(crossing.track.address) \(crossing.body)"
        case .handoff(let handoff): "handoff \(handoff.id)"
        }
    }
}

extension SkyEvent.Kind {
    /// Up to which distance the event is worth an announcement. `nil` if it happens too often.
    var announcementDistance: NauticalMiles? {
        switch self {
        case .distress, .rapidDescent, .supersonic, .interference: 150
        case .refueling: 100
        case .formation: 50
        case .goAround: 25
        case .circling, .militaryLaps, .holding: nil
        }
    }
}
