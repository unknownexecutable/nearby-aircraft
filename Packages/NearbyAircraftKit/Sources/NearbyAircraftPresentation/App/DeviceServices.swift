import Foundation
import NearbyAircraftCapture
import NearbyAircraftCore

/// What the app needs from the device. The tests replace it with a simulated phone.
@MainActor
public protocol DeviceServices: AnyObject {
    /// Is called when the user taps a notification, one of its buttons, or something in the menu of the icon.
    var onOpen: (DeepLink, NotificationAction?) -> Void { get set }

    // MARK: Storage

    /// Returns what was stored, also by an earlier launch, or `nil` if there is nothing.
    ///
    /// - Throws: After a restart of the device, nothing can be read before the user has unlocked it once.
    func data(for key: StorageKey) throws -> Data?
    /// Returns whether the data has been stored. If there is no space left, it only remains until the app is terminated.
    @discardableResult
    func setData(_ data: Data, for key: StorageKey) -> Bool
    /// Tries again to store what is only in memory.
    func storeRemainingData()

    // MARK: Location, network and energy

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
    /// Reports whether the app has to save energy, until the task is cancelled. The user can want it, or the device is hot.
    func observeEnergySaving(_ onChange: (Bool) -> Void) async

    // MARK: Motion

    /// How the user holds the device at the moment. `nil` before ``startMotionUpdates(for:)``, or if the device has no compass.
    var attitude: DeviceAttitude? { get }
    /// Every call needs one of ``stopMotionUpdates(for:)`` later. In between, there can be others.
    func startMotionUpdates(for use: MotionUse)
    func stopMotionUpdates(for use: MotionUse)

    // MARK: Camera

    /// Runs the camera and reports what it does, until the task is cancelled. If necessary, the device asks for the permission.
    /// There can be several calls at the same time.
    func runCamera(_ onChange: (CameraState) -> Void) async
    /// Half of the angle that the camera sees along the longer edge of its picture. `nil` before there has been a picture.
    var cameraFieldOfView: Degrees? { get }
    /// - Parameter factor: More than 1 to see less, but larger.
    func zoomCamera(by factor: Double)
    /// Returns the file of the camera, which can have tens of megabytes.
    func takePicture() async throws -> Data
    /// Makes a JPEG file that is large enough for a card.
    func makePreview(of picture: Data) async throws -> Data
    /// Asks the user for the permission if necessary. Returns whether the app may add pictures to their photo library.
    func requestPhotoLibraryPermission() async -> Bool
    func addToPhotoLibrary(_ picture: Data) async throws
    /// Hands over what the user has photographed while the device was locked, until the task is cancelled.
    ///
    /// - Parameter onPicture: Afterwards, the device deletes the file. If it throws an error, the picture comes again when the user
    ///   opens the app the next time.
    func observeLockedPictures(_ onPicture: (LockedPicture) async throws -> Void) async

    // MARK: Sound

    /// - Parameter volume: From 0 to 1.
    func play(_ sound: SoundEffect, volume: Double)
    /// Returns at the end, or when the task is cancelled.
    func speak(_ call: TrafficCall, units: UnitSystem) async

    // MARK: Notifications

    /// Asks the user for the permission if necessary. Returns whether the app has it.
    func requestNotificationPermission() async -> Bool
    /// Shows a single notification.
    ///
    /// - Parameter alerts: At least one, all of the same rule. The latest one is first.
    func notify(of alerts: [AircraftAlert], units: UnitSystem) async
    /// Notifies the user of an aircraft of a rare type.
    ///
    /// - Parameter date: When it comes into view.
    func notify(of view: UpcomingView, at date: Date) async
    /// Tells the user at a date where to look for the followed flight. The notification takes the place of an earlier one.
    func scheduleNotification(for view: UpcomingView, of flight: String, at date: Date) async
    /// Tells the user that the followed flight has landed.
    func notify(ofLandingOf flight: FollowedFlight) async
    /// Notifies the user at a date. The notification takes the place of the one for another pass.
    func scheduleNotification(for pass: SpaceStationPass, at date: Date) async
    /// Notifies the user of the day at a date. The notification takes the place of an earlier one.
    func scheduleNotification(for day: DailyReport, at date: Date) async
    /// Removes the scheduled notification of a kind, if there is one.
    func removeNotification(of kind: NotificationKind)

    /// Tells the user about an aircraft that a friend has handed off to them.
    func notify(of handoff: FriendsModel.IncomingHandoff) async

    // MARK: Friends

    var friendCloud: any FriendCloud { get }
    var onFriendsChange: (FriendsChange) async -> Void { get set }

    /// Shows something to everybody in the current call. The device asks the user first.
    func startScopeCall(_ scope: SharedScope) async throws
    /// Is called when the user shares a scope with others, also if one of them has started it, and with `nil` at the end.
    var onScopeCall: (ScopeCall?) -> Void { get set }

    // MARK: Copies of the collection

    /// What the devices of the user have stored in their iCloud, by the names that they have chosen. It remains there when the user
    /// deletes the app. Empty while iCloud is not available.
    var collectionCopies: [String: Data] { get }
    /// - Parameter data: At most a megabyte for all copies together, or `nil` to remove the copy.
    func setCollectionCopy(_ data: Data?, named name: String)
    /// Calls `onChange` at the beginning and whenever another device has changed something, until the task is cancelled. After an
    /// installation of the app, what is in iCloud only appears after a moment. What the app has stored before that is lost.
    func observeCollectionCopies(_ onChange: () async -> Void) async

    // MARK: Search

    /// Adds cards to the search of the device, or replaces them there.
    func indexCards(_ cards: [CollectionOverview.Entry]) async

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
    ///
    /// - Parameter name: Appears in the report if iOS terminates the app because it takes too long.
    func beginBackgroundTask(_ name: String) -> @MainActor () -> Void
    /// Asks the device to wake the app up some time later.
    func scheduleBackgroundRefresh()
    func reloadWidgets()
}

/// What needs to know how the user holds the device.
public enum MotionUse: Sendable {
    /// The picture has to follow every movement.
    case sight
    /// The direction once in a while is enough.
    case voice
    /// Only how the device leans, for the light on a card.
    case card
}

public enum CameraState: Sendable {
    case off
    case on
    /// The user or a restriction of the device forbids it.
    case denied
    /// The device has no camera, or something else needs it, for example a call with video.
    case unavailable
}

public struct NetworkState: Sendable, Equatable {
    public var isOnline: Bool
    public var dataUsage: DataUsage

    public init(isOnline: Bool, dataUsage: DataUsage) {
        self.isOnline = isOnline
        self.dataUsage = dataUsage
    }
}
