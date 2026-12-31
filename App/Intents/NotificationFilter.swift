import AppIntents
import Foundation
import NearbyAircraftPresentation

/// Chooses in the settings of a Focus which notifications appear while it is on. iOS itself compares them with the predicate.
struct NotificationFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Choose Notifications"
    static let description = IntentDescription(
        "Only these notifications appear while the Focus is on."
    )

    // The titles are those of ``NotificationKind/name``. The build only accepts literals.
    @Parameter(title: "Alerts", default: true) var showsAlerts: Bool
    @Parameter(title: "Rare types", default: false) var showsRareTypes: Bool
    @Parameter(title: "Followed flight", default: true) var showsFollowedFlight: Bool
    @Parameter(title: "Friends", default: true) var showsHandoffs: Bool
    @Parameter(title: "Space Station", default: true) var showsSpaceStation: Bool
    @Parameter(title: "Picture of the day", default: false) var showsDay: Bool

    private var kinds: [NotificationKind] {
        NotificationKind.allCases.filter { kind in
            switch kind {
            case .alert: showsAlerts
            case .rareType: showsRareTypes
            case .followedFlight: showsFollowedFlight
            case .handoff: showsHandoffs
            case .spaceStation: showsSpaceStation
            case .day: showsDay
            }
        }
    }

    var displayRepresentation: DisplayRepresentation {
        let names = kinds.map { String(localized: $0.name) }.formatted(.list(type: .and))
        return DisplayRepresentation(title: "Notifications", subtitle: kinds.isEmpty ? "None" : "\(names)")
    }

    var appContext: FocusFilterAppContext {
        FocusFilterAppContext(
            notificationFilterPredicate: NSPredicate(format: "SELF IN %@", argumentArray: [kinds.map(\.rawValue)])
        )
    }

    func perform() async throws -> some IntentResult { .result() }
}
