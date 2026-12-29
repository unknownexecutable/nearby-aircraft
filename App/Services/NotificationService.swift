import Foundation
import NearbyAircraftPresentation
import OSLog
import UserNotifications

/// Shows notifications, and tells the app when the user taps one.
@MainActor
final class NotificationService: NSObject {
    /// Receives the link of the notification.
    var onOpen: (URL) -> Void = { _ in }

    private nonisolated static let urlKey = "url"

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    /// Asks the user for the permission if necessary. Returns whether the app has it.
    func requestPermission() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            Logger.app.error("The permission cannot be requested: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// - Parameters:
    ///   - identifier: The notification replaces an earlier one with the same identifier.
    ///   - group: iOS shows notifications of the same group as a stack.
    ///   - date: When the notification appears, or `nil` for at once.
    func add(
        _ identifier: String,
        group: String,
        title: String,
        body: String,
        link: DeepLink,
        date: Date? = nil
    ) async {
        let content = UNMutableNotificationContent()
        content.threadIdentifier = group
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = [Self.urlKey: link.url.absoluteString]
        // The interval has to be positive.
        let trigger =
            if let date {
                UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            } else {
                nil as UNTimeIntervalNotificationTrigger?
            }
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            Logger.app.notice("A notification cannot be shown: \(String(describing: error), privacy: .public)")
        }
    }

    /// Removes a notification that has not appeared yet.
    func remove(_ identifier: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    // iOS calls these methods on the main thread and expects the completion handlers there as well.

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let text = response.notification.request.content.userInfo[Self.urlKey] as? String
        MainActor.assumeIsolated {
            if let url = text.flatMap({ URL(string: $0) }) { onOpen(url) }
        }
        completionHandler()
    }
}
