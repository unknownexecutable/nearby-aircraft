import Foundation
import NearbyAircraftCore

/// What the app needs from the device. The tests replace it with a simulated phone.
@MainActor
public protocol DeviceServices: AnyObject {
    /// Is called with a ``DeepLink`` when the user taps a notification.
    var onOpen: (URL) -> Void { get set }

    // MARK: Storage

    /// Returns what was stored, also by an earlier launch.
    func data(for key: StorageKey) -> Data?
    func setData(_ data: Data, for key: StorageKey)

    // MARK: Location and network

    /// Whether the user or a restriction of the device forbids the use of the location.
    var isLocationDenied: Bool { get }
    /// Whether the user shares a location that can be off by some miles.
    var isLocationApproximate: Bool { get }
    /// Reports the location whenever it changes, until the task is cancelled. If necessary, the device asks for the permission.
    func observeLocation(_ onChange: (UserLocation) -> Void) async
    /// Determines the location once. Returns ``UserLocation/unknown`` if it takes too long.
    func currentLocation(timeout: Seconds) async -> UserLocation
    /// Reports the state of the network whenever it changes, until the task is cancelled.
    func observeNetwork(_ onChange: (NetworkState) async -> Void) async

    // MARK: Notifications

    /// Asks the user for the permission if necessary. Returns whether the app has it.
    func requestNotificationPermission() async -> Bool
    /// Shows a single notification.
    ///
    /// - Parameter alerts: At least one, all of the same rule. The latest one is first.
    func notify(of alerts: [AircraftAlert], units: UnitSystem) async
    /// Notifies the user at a date. The notification takes the place of the one for another pass.
    func scheduleNotification(for pass: SpaceStationPass, at date: Date) async
    func removeSpaceStationNotification()

    // MARK: Live Activities

    /// The aircraft with a Live Activity that has not ended.
    var liveActivities: [AircraftAddress] { get }
    /// Also replaces one that the device has ended. Returns `false` if the user has turned Live Activities off.
    func startLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent) -> Bool
    func updateLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent) async
    /// - Parameter content: What remains on the Lock Screen for a while. Without it, the activity disappears at once.
    func endLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent?) async

    // MARK: Background

    /// Keeps the app running after the user has left it, until the result is called.
    func beginBackgroundTask() -> @MainActor () -> Void
    /// Asks the device to wake the app up some time later.
    func scheduleBackgroundRefresh()
    func reloadWidgets()
}

public enum StorageKey: String, Sendable, CaseIterable {
    case settings
    case hasFinishedWelcome
    /// The identifiers of the alerts of which the user was notified.
    case notifiedAlerts
    case lastLiveActivity
}

public struct NetworkState: Sendable, Equatable {
    public var isOnline: Bool
    public var dataUsage: DataUsage

    public init(isOnline: Bool, dataUsage: DataUsage) {
        self.isOnline = isOnline
        self.dataUsage = dataUsage
    }
}

extension DeviceServices {
    /// Returns `nil` if there is no value, or if another version of the app has stored it in a form that is not supported.
    func value<Value: Decodable>(_ type: Value.Type, for key: StorageKey) -> Value? {
        data(for: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    func setValue(_ value: some Encodable, for key: StorageKey) {
        // The only values that cannot be encoded are infinite numbers. Then the old value remains.
        if let data = try? JSONEncoder().encode(value) { setData(data, for: key) }
    }
}
