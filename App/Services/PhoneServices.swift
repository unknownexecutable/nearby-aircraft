import BackgroundTasks
import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation
import Network
import OSLog
import UIKit
import WidgetKit

/// The services of iOS.
@MainActor
final class PhoneServices: DeviceServices {
    let notifications = NotificationService()

    nonisolated static let refreshTaskIdentifier = (Bundle.main.bundleIdentifier ?? "") + ".refresh"

    // MARK: Storage

    func data(for key: StorageKey) -> Data? { defaults(for: key).data(forKey: key.rawValue) }

    func setData(_ data: Data, for key: StorageKey) { defaults(for: key).set(data, forKey: key.rawValue) }

    /// The widgets need the settings, too.
    private func defaults(for key: StorageKey) -> UserDefaults { key == .settings ? AppGroup.defaults : .standard }

    // MARK: Network

    func observeNetwork(_ onChange: (NetworkState) async -> Void) async {
        for await path in NWPathMonitor() {
            let dataUsage: DataUsage = path.isConstrained ? .minimal : path.isExpensive ? .reduced : .unrestricted
            await onChange(NetworkState(isOnline: path.status == .satisfied, dataUsage: dataUsage))
        }
    }

    // MARK: Background

    func beginBackgroundTask() -> @MainActor () -> Void {
        let assertion = BackgroundAssertion("Close the databases")
        return { assertion.end() }
    }

    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // The user can turn background refresh off.
            Logger.app.notice("The refresh cannot be scheduled: \(String(describing: error), privacy: .public)")
        }
    }

    func reloadWidgets() { WidgetCenter.shared.reloadAllTimelines() }
}

/// Lets the app finish something after it has entered the background.
@MainActor
private final class BackgroundAssertion {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        // iOS terminates the app if it takes too long and does not end the task itself.
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
