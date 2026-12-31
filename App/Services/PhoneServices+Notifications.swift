import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation

extension PhoneServices {
    var onOpen: (DeepLink, NotificationAction?) -> Void {
        get { notifications.onOpen }
        set { notifications.onOpen = newValue }
    }

    func requestNotificationPermission() async -> Bool { await notifications.requestPermission() }

    func notify(of alerts: [AircraftAlert], units: UnitSystem) async {
        guard let latest = alerts.first else { return }
        let isSingle = alerts.count == 1
        await notifications.add(
            AppNotification(
                kind: .alert,
                identifier: latest.id.uuidString,
                group: latest.ruleID.uuidString,
                title: latest.ruleName,
                body: isSingle
                    ? description(of: latest, units) : alerts.map(\.aircraftName).formatted(.list(type: .and)),
                link: isSingle ? .aircraft(latest.address) : .alerts,
                hasActions: isSingle,
                type: isSingle ? latest.type : nil
            )
        )
    }

    private func description(of alert: AircraftAlert, _ units: UnitSystem) -> String {
        let distance = alert.distance.map { String(localized: "\(units.text(distance: $0)) away") }
        let details = [alert.aircraftName, alert.type.string, units.text(altitude: alert.altitude), distance]
        return details.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func notify(of view: UpcomingView, at date: Date) async {
        let type = view.track.typeName
        let (time, direction) = (date.formatted(date: .omitted, time: .shortened), view.position.azimuth.directionName)
        await notifications.add(
            AppNotification(
                kind: .rareType,
                identifier: "type-\(view.track.type)",
                group: "types",
                title: String(localized: "\(type) on its way"),
                body: String(localized: "\(view.track.name) comes into view at about \(time). Look \(direction)."),
                link: .aircraft(view.id),
                hasActions: true,
                type: view.track.type
            )
        )
    }

    func scheduleNotification(for view: UpcomingView, of flight: String, at date: Date) async {
        let direction = view.position.azimuth.directionName
        await notifications.add(
            AppNotification(
                kind: .followedFlight,
                identifier: NotificationKind.followedFlight.rawValue,
                group: NotificationKind.followedFlight.rawValue,
                title: String(localized: "\(flight) comes into view"),
                body: String(localized: "\(view.track.typeName), in about a minute. Look \(direction)."),
                link: .sight(view.id),
                type: view.track.type,
                date: date
            )
        )
    }

    func removeNotification(of kind: NotificationKind) { notifications.remove(kind.rawValue) }

    func notify(ofLandingOf flight: FollowedFlight) async {
        guard let track = flight.track else { return }
        await notifications.add(
            AppNotification(
                kind: .followedFlight,
                identifier: "landing",
                group: NotificationKind.followedFlight.rawValue,
                title: flight.status == .landed
                    ? String(localized: "\(flight.name) has landed")
                    : String(localized: "\(flight.name) has probably landed"),
                body: flight.landing?.runway ?? track.typeName,
                link: .aircraft(track.address),
                type: track.type
            )
        )
    }

    func scheduleNotification(for pass: SpaceStationPass, at date: Date) async {
        let direction = pass.start.azimuth.directionName
        let time = pass.start.date.formatted(date: .omitted, time: .shortened)
        let elevation = Int(pass.peak.elevation.rounded())
        await notifications.add(
            AppNotification(
                kind: .spaceStation,
                identifier: NotificationKind.spaceStation.rawValue,
                group: NotificationKind.spaceStation.rawValue,
                title: String(localized: "The Space Station is about to pass"),
                body: String(localized: "Look \(direction) at \(time). It rises to \(elevation)°."),
                link: .spaceStation,
                date: date
            )
        )
    }

    func scheduleNotification(for day: DailyReport, at date: Date) async {
        let types = String(inflecting: "^[\(day.types.count) type](inflect: true)")
        var sentences = [String(localized: "\(day.log.aircraftCount) aircraft of \(types).")]
        if !day.newTypes.isEmpty {
            let names = day.newTypes.prefix(3).map(\.name).formatted(.list(type: .and))
            sentences.append(
                day.newTypes.count > 3
                    ? String(localized: "\(day.newTypes.count) of them are new for you.")
                    : String(localized: "New for you: \(names).")
            )
        }
        await notifications.add(
            AppNotification(
                kind: .day,
                identifier: NotificationKind.day.rawValue,
                group: NotificationKind.day.rawValue,
                title: String(localized: "Your picture of the day"),
                body: sentences.joined(separator: " "),
                link: .dayPicture,
                date: date
            )
        )
    }

    func notify(of incoming: FriendsModel.IncomingHandoff) async {
        let handoff = incoming.handoff
        let (time, direction) = (handoff.timeText, handoff.azimuth.directionName)
        await notifications.add(
            AppNotification(
                kind: .handoff,
                identifier: handoff.id.uuidString,
                group: "handoffs",
                title: String(localized: "\(handoff.typeName) from \(incoming.sender.name)"),
                body: String(localized: "\(handoff.name) comes into view at about \(time). Look \(direction)."),
                link: .aircraft(handoff.aircraft),
                hasActions: true,
                type: handoff.type
            )
        )
    }
}
