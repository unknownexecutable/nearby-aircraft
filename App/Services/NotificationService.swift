import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation
import OSLog
import UIKit
import UserNotifications

struct AppNotification {
    let kind: NotificationKind
    /// The notification replaces an earlier one with the same identifier.
    let identifier: String
    /// iOS shows notifications of the same group as a stack.
    let group: String
    let title: String
    let body: String
    /// What it opens.
    let link: DeepLink
    /// Whether it has buttons for the aircraft that it opens.
    var hasActions = false
    /// Its picture appears next to the text.
    var type: ShortCode?
    /// When the notification appears, or `nil` for at once.
    var date: Date?
}

/// Shows notifications, and tells the app what the user does with them.
@MainActor
final class NotificationService: NSObject {
    var onOpen: (DeepLink, NotificationAction?) -> Void = { _, _ in }

    private nonisolated static let linkKey = "link"
    private static let aircraftCategory = "aircraft"

    override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let actions = NotificationAction.allCases.map { action in
            UNNotificationAction(
                identifier: action.rawValue,
                title: String(localized: action.name),
                options: .foreground,
                icon: UNNotificationActionIcon(systemImageName: action.symbolName)
            )
        }
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.aircraftCategory,
                actions: actions,
                intentIdentifiers: [],
                options: []
            )
        ])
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

    func add(_ notification: AppNotification) async {
        let content = UNMutableNotificationContent()
        content.threadIdentifier = notification.group
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.userInfo = [Self.linkKey: notification.link.url.absoluteString]
        content.interruptionLevel = notification.kind.isUrgent ? .timeSensitive : .active
        content.filterCriteria = notification.kind.rawValue
        if notification.hasActions { content.categoryIdentifier = Self.aircraftCategory }
        if let picture = notification.type.flatMap(pictureFile) {
            do {
                content.attachments = [try UNNotificationAttachment(identifier: "card", url: picture)]
            } catch {
                Logger.app.notice("A picture cannot be shown: \(String(describing: error), privacy: .public)")
            }
        }
        // The interval has to be positive.
        let trigger =
            if let date = notification.date {
                UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            } else {
                nil as UNTimeIntervalNotificationTrigger?
            }
        let request = UNNotificationRequest(identifier: notification.identifier, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            Logger.app.notice("A notification cannot be shown: \(String(describing: error), privacy: .public)")
        }
    }

    /// Draws the card of a type. iOS moves the file when it shows the notification.
    private func pictureFile(for type: ShortCode) -> URL? {
        guard let type = Atlas.bundled.aircraftType(type),
            let data = CardFace(thumbnailOf: type, .seen).picture().pngData()
        else { return nil }
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        do {
            try data.write(to: file)
            return file
        } catch {
            Logger.app.notice("A picture cannot be stored: \(String(describing: error), privacy: .public)")
            return nil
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
        let text = response.notification.request.content.userInfo[Self.linkKey] as? String
        let action = NotificationAction(rawValue: response.actionIdentifier)
        MainActor.assumeIsolated {
            if let link = text.flatMap({ URL(string: $0) }).flatMap(DeepLink.init) { onOpen(link, action) }
        }
        completionHandler()
    }
}
