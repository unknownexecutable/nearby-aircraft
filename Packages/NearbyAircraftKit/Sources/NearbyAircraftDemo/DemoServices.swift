import Foundation
import NearbyAircraftCapture
import NearbyAircraftCore
import NearbyAircraftPresentation
import NearbyAircraftTestKit

/// A phone in San Francisco through which the user looks at an aircraft. Most of what the app shows outside of its own pages is
/// missing.
@MainActor
final class DemoServices: DeviceServices {
    /// The services do not keep it alive.
    weak var model: AppModel?
    private let storage: ValueStorage
    private let picture: Data
    /// The files of the app exist as long as this object.
    private let folder: TemporaryFolder
    /// What the user looks at.
    private var target: AircraftAddress?

    let friendCloud: any FriendCloud
    var onOpen: (DeepLink, NotificationAction?) -> Void = { _, _ in }
    var onFriendsChange: (FriendsChange) async -> Void = { _ in }
    var onScopeCall: (ScopeCall?) -> Void = { _ in }

    init(in folder: TemporaryFolder, picture: Data, friends: [Data]) {
        self.folder = folder
        self.picture = picture
        storage = ValueStorage(in: folder.url)
        friendCloud = DemoCloud(entries: friends)
        setData(Data("true".utf8), for: .hasFinishedWelcome)
    }

    // MARK: Storage

    func data(for key: StorageKey) throws -> Data? { try storage.data(for: key) }

    @discardableResult
    func setData(_ data: Data, for key: StorageKey) -> Bool {
        // It only matters until the end of the process.
        try? storage.setData(data, for: key)
        return true
    }

    func storeRemainingData() {}

    // MARK: Location, network and energy

    let isLocationDenied = false
    let isLocationApproximate = false

    func observeLocation(_ onChange: (UserLocation) -> Void) async { onChange(.known(.sanFrancisco)) }

    func currentLocation(timeout: Seconds) async -> UserLocation { .known(.sanFrancisco) }

    func observeNetwork(_ onChange: (NetworkState) async -> Void) async {
        await onChange(NetworkState(isOnline: true, dataUsage: .unrestricted))
    }

    func observeEnergySaving(_ onChange: (Bool) -> Void) async {}

    // MARK: Copies of the collection

    let collectionCopies: [String: Data] = [:]
    func setCollectionCopy(_ data: Data?, named name: String) {}
    func observeCollectionCopies(_ onChange: () async -> Void) async {}

    // MARK: Sight

    var attitude: DeviceAttitude? {
        guard let model, let scene = model.scene.value else { return nil }
        let now = model.clock.now
        let flights = scene.nearbyFlights(at: now)
        let flight =
            flights.first { $0.id == target } ?? flights.first { (15...50).contains($0.skyPosition.elevation) }
            ?? flights.first
        target = flight?.id
        return flight.map { DeviceAttitude(azimuth: $0.skyPosition.azimuth, elevation: $0.skyPosition.elevation) }
    }

    func startMotionUpdates(for use: MotionUse) {}
    func stopMotionUpdates(for use: MotionUse) {}

    func runCamera(_ onChange: (CameraState) -> Void) async {
        onChange(.on)
        // Until the task is cancelled.
        try? await Task.sleep(for: .seconds(86_400))
    }

    let cameraFieldOfView: Degrees? = 35
    func zoomCamera(by factor: Double) {}
    func takePicture() async throws -> Data { picture }
    func makePreview(of picture: Data) async throws -> Data { picture }
    func requestPhotoLibraryPermission() async -> Bool { true }
    func addToPhotoLibrary(_ picture: Data) async throws {}
    func observeLockedPictures(_ onPicture: (LockedPicture) async throws -> Void) async {}

    // MARK: Friends

    func startScopeCall(_ scope: SharedScope) async {}

    /// The group of the user, in which three friends have shared something.
    private struct DemoCloud: FriendCloud {
        let entries: [Data]

        func userID() async throws(FriendCloudError) -> String { "robin" }
        func groups() async throws(FriendCloudError) -> [FriendGroup] { [FriendGroup(id: "robin", entries: entries)] }
        func share(_ entry: Data, as name: String, in group: FriendGroup.ID) async throws(FriendCloudError) {}
        func removeEntries() async throws(FriendCloudError) {}
        func invitation() async throws(FriendCloudError) -> URL { URL(filePath: "/share/robin") }
        func deleteGroup() async throws(FriendCloudError) {}
        func leave() async throws(FriendCloudError) {}
    }

    // MARK: Outside of the app

    func play(_ sound: SoundEffect, volume: Double) {}
    func speak(_ call: TrafficCall, units: UnitSystem) async {}
    func requestNotificationPermission() async -> Bool { true }
    func notify(of alerts: [AircraftAlert], units: UnitSystem) async {}
    func notify(of view: UpcomingView, at date: Date) async {}
    func scheduleNotification(for view: UpcomingView, of flight: String, at date: Date) async {}
    func notify(ofLandingOf flight: FollowedFlight) async {}
    func scheduleNotification(for pass: SpaceStationPass, at date: Date) async {}
    func scheduleNotification(for day: DailyReport, at date: Date) async {}
    func removeNotification(of kind: NotificationKind) {}
    func notify(of handoff: FriendsModel.IncomingHandoff) async {}
    func indexCards(_ cards: [CollectionOverview.Entry]) async {}

    private(set) var activity: FlightActivityContent?
    private(set) var liveActivities: [AircraftAddress] = []

    func startLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent) -> Bool {
        (liveActivities, activity) = ([aircraft], content)
        return true
    }

    func updateLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent) async {
        activity = content
    }

    func endLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent?) async {
        (liveActivities, activity) = ([], nil)
    }

    func beginBackgroundTask(_ name: String) -> @MainActor () -> Void { {} }
    func scheduleBackgroundRefresh() {}
    func reloadWidgets() {}
}
