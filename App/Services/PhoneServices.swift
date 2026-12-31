import BackgroundTasks
import CoreMotion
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
    /// There is only one phone, and iOS creates the delegate of the app itself.
    static let shared = PhoneServices()

    let cloud = CloudKitFriends()
    var friendCloud: any FriendCloud { cloud }
    var onFriendsChange: (FriendsChange) async -> Void = { _ in }
    var onScopeCall: (ScopeCall?) -> Void = { _ in }
    /// What the user has shown to others last.
    var startedScope: SharedScope?
    var scopeCallTask: Task<Void, Never>?

    let notifications = NotificationService()
    let motionManager = CMMotionManager()
    /// What needs the motion at the moment.
    var motionUses: [MotionUse] = []
    let camera = Camera()
    /// `nil` before the camera has been used.
    var lens: Lens?
    let sounds = Sounds()
    let voice = Voice()

    nonisolated static let refreshTaskIdentifier = (Bundle.main.bundleIdentifier ?? "") + ".refresh"

    // MARK: Storage

    func data(for key: StorageKey) throws -> Data? { try AppGroup.values.data(for: key) }

    @discardableResult
    func setData(_ data: Data, for key: StorageKey) -> Bool {
        do {
            try AppGroup.values.setData(data, for: key)
            return true
        } catch {
            Logger.app.error("A value cannot be stored: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    func storeRemainingData() {
        do {
            try AppGroup.values.writeRemainingValues()
        } catch {
            Logger.app.error("There are still values only in memory: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: Network and energy

    func observeNetwork(_ onChange: (NetworkState) async -> Void) async {
        for await state in AsyncStream(from: { NWPathMonitor().map { NetworkState($0) } }) { await onChange(state) }
    }

    func observeEnergySaving(_ onChange: (Bool) -> Void) async {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let observers = [.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in continuation.yield() }
        }
        defer { for observer in observers { NotificationCenter.default.removeObserver(observer) } }
        continuation.yield()
        for await _ in changes {
            let device = ProcessInfo.processInfo
            onChange(device.isLowPowerModeEnabled || [.serious, .critical].contains(device.thermalState))
        }
    }

    // MARK: Background

    func beginBackgroundTask(_ name: String) -> @MainActor () -> Void {
        let assertion = BackgroundAssertion(name)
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

extension NetworkState {
    fileprivate init(_ path: NWPath) {
        let dataUsage: DataUsage = path.isConstrained ? .minimal : path.isExpensive ? .reduced : .unrestricted
        self.init(isOnline: path.status == .satisfied, dataUsage: dataUsage)
    }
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
