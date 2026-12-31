import Foundation
import NearbyAircraftCore

extension AppModel {
    /// Whether there is anything on the picture of the day, and no hours are missing because of the settings.
    public var isDayPictureAvailable: Bool {
        // The map of the surroundings can be that of a friend.
        !isVisitingFriend && spottedToday.value.aircraftCount > 0 && settings.core.recordedHours >= 24
            && settings.core.radius >= DayPicture.minimumRadius
    }

    /// Returns the picture of the day so far, or `nil` while it is not known where the user is.
    ///
    /// - Parameter texts: The words for a report and for how long the traffic was received.
    public func dayPicture(_ texts: (DailyReport, Seconds) -> DayPicture.Texts) async throws -> DayPicture? {
        guard let traffic = try await core.dailyTraffic() else { return nil }
        let report = core.dailyReport
        return await DayPicture(of: traffic, report.types, on: core.baseMap.value, texts(report, traffic.duration))
    }

    // MARK: Evening

    private static let eveningHour = 20

    func announcesDayDidChange() async {
        if settings.announcesDay { await requestNotificationPermission() }
        await announceDay()
    }

    /// Schedules a notification for the evening with what is known until now. The next one takes its place.
    func announceDay() async {
        guard settings.announcesDay else { return services.removeNotification(of: .day) }
        let report = core.dailyReport
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = core.environment.timeZone
        guard isDayPictureAvailable,
            let evening = calendar.date(bySettingHour: Self.eveningHour, minute: 0, second: 0, of: report.date),
            evening > report.date
        else { return }
        await services.scheduleNotification(for: report, at: evening)
    }
}
