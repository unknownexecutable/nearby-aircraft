import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation

extension PhoneServices {
    private static let spaceStationIdentifier = "space-station"

    var onOpen: (URL) -> Void {
        get { notifications.onOpen }
        set { notifications.onOpen = newValue }
    }

    func requestNotificationPermission() async -> Bool { await notifications.requestPermission() }

    func notify(of alerts: [AircraftAlert], units: UnitSystem) async {
        guard let latest = alerts.first else { return }
        let isSingle = alerts.count == 1
        await notifications.add(
            latest.id.uuidString,
            group: latest.ruleID.uuidString,
            title: latest.ruleName,
            body: isSingle ? description(of: latest, units) : alerts.map(\.aircraftName).formatted(.list(type: .and)),
            link: isSingle ? .aircraft(latest.address) : .alerts
        )
    }

    private func description(of alert: AircraftAlert, _ units: UnitSystem) -> String {
        let distance = alert.distance.map { String(localized: "\(units.text(distance: $0)) away") }
        let details = [alert.aircraftName, alert.type.string, units.text(altitude: alert.altitude), distance]
        return details.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func scheduleNotification(for pass: SpaceStationPass, at date: Date) async {
        let direction = pass.start.azimuth.compassText
        let time = pass.start.date.formatted(date: .omitted, time: .shortened)
        let elevation = Int(pass.peak.elevation.rounded())
        await notifications.add(
            Self.spaceStationIdentifier,
            group: Self.spaceStationIdentifier,
            title: String(localized: "The Space Station is about to pass"),
            body: String(localized: "Look \(direction) at \(time). It rises to \(elevation)°."),
            link: .nearby,
            date: date
        )
    }

    func removeSpaceStationNotification() { notifications.remove(Self.spaceStationIdentifier) }
}
