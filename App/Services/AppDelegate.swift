@preconcurrency import CloudKit
import NearbyAircraftPresentation
import OSLog
import UIKit

/// Receives what SwiftUI does not offer: the silent notifications of iCloud, the links to the groups of friends, and the menu of
/// the icon on the Home Screen.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // This does not ask the user anything.
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        await PhoneServices.shared.onFriendsChange(.entries)
        return .newData
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        // They have launched the app.
        if let invitation = options.cloudKitShareMetadata { PhoneServices.shared.join(invitation) }
        if let item = options.shortcutItem { PhoneServices.shared.open(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

private final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ scene: UIWindowScene, userDidAcceptCloudKitShareWith invitation: CKShare.Metadata) {
        PhoneServices.shared.join(invitation)
    }

    func windowScene(
        _ scene: UIWindowScene,
        performActionFor item: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(PhoneServices.shared.open(item))
    }
}

extension PhoneServices {
    /// Opens what the user has chosen in the menu of the icon. The type of an item is a link.
    @discardableResult
    fileprivate func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard let link = URL(string: item.type).flatMap(DeepLink.init) else { return false }
        onOpen(link, nil)
        return true
    }

    /// Joins the group of a friend.
    func join(_ invitation: CKShare.Metadata) {
        Task {
            do throws(FriendCloudError) {
                try await cloud.join(invitation)
                await onFriendsChange(.invitation(nil))
            } catch {
                Logger.app.error("The group cannot be joined: \(String(describing: error), privacy: .public)")
                await onFriendsChange(.invitation(error))
            }
        }
    }
}
