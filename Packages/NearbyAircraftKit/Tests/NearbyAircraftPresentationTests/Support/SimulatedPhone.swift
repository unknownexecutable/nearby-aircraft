import Foundation
import NearbyAircraftCapture
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

/// A phone on which the whole app runs. Tests do what the user and iOS can do, and look at what iOS shows.
@MainActor
final class SimulatedPhone {
    nonisolated let device: TestDevice

    // MARK: State of iOS

    /// ``UserLocation/unknown`` as long as the user has not answered the question for the permission.
    var location: UserLocation {
        get { locations.value }
        set { locations.sendIfChanged(newValue) }
    }
    private let locations: AsyncCurrentValue<UserLocation>
    var isLocationApproximate = false
    let network = AsyncCurrentValue(NetworkState(isOnline: true, dataUsage: .unrestricted))
    /// Whether the user has turned on the Low Power Mode, or the phone is hot.
    let savesEnergy = AsyncCurrentValue(false)
    /// How the user holds the phone. `nil` if it has no compass.
    var heldAttitude: DeviceAttitude?
    private(set) var motionUses: [MotionUse] = []
    /// What the app gets when it wants to use the camera.
    var camera: CameraState {
        get { cameraStates.value }
        set { cameraStates.sendIfChanged(newValue) }
    }
    private let cameraStates = AsyncCurrentValue(CameraState.on)
    /// What the camera sees along the longer edge of its picture, from the middle.
    var zoomedFieldOfView: Degrees = 35
    fileprivate(set) var cameraUseCount = 0
    var isCameraBroken = false
    /// Whether there is not enough memory to read a file of the camera.
    var isMemoryFull = false
    /// How long the phone needs to read a file of the camera.
    var previewDuration: Seconds = 0.1
    private(set) var previewCount = 0
    /// `nil` as long as the user has not answered the question for the permission.
    var allowsPhotoLibrary: Bool? = true
    var isPhotoLibraryFull = false
    /// The photo library never accepts it.
    static let damagedPicture = Data("damaged".utf8)
    /// What the user has photographed with the camera on the Lock Screen.
    private(set) var lockedPictures: [Data] = []
    /// What the user did not want to keep.
    var deletedPictures: Set<Data> = []
    private let lockedPictureCount = AsyncCurrentValue(0)
    /// How often the user has opened that camera.
    private var lockedSessionCount = 0
    private var pictureCount = 0
    fileprivate(set) var photoLibrary: [Data] = []
    var allowsNotifications = true
    var allowsLiveActivities = true
    /// Whether iOS runs the action of a button that is made for Live Activities.
    var isRunningActivityIntent = false
    let storage: ValueStorage
    /// Whether there is no space for the values that the app stores.
    var isStorageFull: Bool {
        get { hasNoSpace.value }
        set { hasNoSpace.withLock { $0 = newValue } }
    }
    private let hasNoSpace: Locked<Bool>
    let iCloud: SimulatedCloud.Account
    /// Whether the phone knows what is in iCloud. It loads that after the installation of the app.
    private var hasLoadedCopies = false

    // MARK: What the app has done

    private(set) var hasAskedForLocation = false
    private(set) var hasAskedForNotifications = false
    /// The alerts in each notification.
    private(set) var notifications: [[AircraftAlert]] = []
    var notifiedAlerts: [AircraftAlert] { notifications.flatMap(\.self) }
    private(set) var notifiedViews: [UpcomingView] = []
    private(set) var lookUpNotification: (view: UpcomingView, flight: String, date: Date)?
    /// The names of the flights.
    private(set) var notifiedLandings: [String] = []
    private(set) var spaceStationNotification: (pass: SpaceStationPass, date: Date)?
    private(set) var dayNotification: (report: DailyReport, date: Date)?
    private(set) var notifiedHandoffs: [FriendsModel.IncomingHandoff] = []
    private(set) var spokenCalls: [TrafficCall] = []
    private(set) var playedSounds: [(sound: SoundEffect, volume: Double, time: Timestamp)] = []
    /// What the search of the phone finds.
    private(set) var indexedCards: [ShortCode: CardFace.State] = [:]
    fileprivate(set) var startedScopeCall: SharedScope?
    /// Whether iOS does not allow the app to show something to the others in a call.
    var refusesScopeCalls = false
    /// Those that have not ended.
    private(set) var activities: [AircraftAddress: FlightActivityContent] = [:]
    private var activityStarts: [AircraftAddress: Date] = [:]
    /// What has remained on the Lock Screen.
    private(set) var endedActivities: [AircraftAddress: FlightActivityContent] = [:]
    private(set) var widgetReloadCount = 0
    private var isRefreshScheduled = false
    private(set) var backgroundTaskCount = 0

    // MARK: App

    private var process: AppModel?
    private(set) var killedProcesses: [AppModel] = []

    /// Has to be called before a loop over values of the phone does something. If the process with this loop does not exist any more,
    /// it never returns.
    private func expectRunning(_ app: AppModel?) async {
        if app !== process { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }
    }

    private var isAppOpen = false
    /// The tab and the page that are visible, and the tasks of their views.
    private struct VisibleTab: Equatable {
        let tab: AppModel.Tab
        let isMapShown: Bool
    }

    private var visibleTab: (tab: VisibleTab, task: Task<Void, Never>?)?
    private var visiblePage: (page: AppModel.Page, task: Task<Void, Never>?)?
    /// The task of the sight, which covers everything else.
    private var sightTask: Task<Void, Never>?
    var onOpen: (DeepLink, NotificationAction?) -> Void = { _, _ in }
    var onFriendsChange: (FriendsChange) async -> Void = { _ in }
    var onScopeCall: (ScopeCall?) -> Void = { _ in }

    static let screenSize = CGSize(width: 402, height: 874)

    /// - Parameters:
    ///   - sky: The default is random traffic around the user.
    ///   - user: The account in iCloud, where `cloud` connects several phones.
    nonisolated init(
        seed: UInt64 = 1,
        location: UserLocation = .known(.sanFrancisco),
        sky: SimulatedSky = SimulatedSky(count: 60, around: .sanFrancisco, radius: 60, seed: 3),
        user: String = "robin",
        cloud: SimulatedCloud = SimulatedCloud()
    ) throws {
        device = try TestDevice(seed: seed, sky: sky)
        iCloud = SimulatedCloud.Account(user: user, cloud: cloud, clock: device.simulation.environment.clock)
        locations = AsyncCurrentValue(location)
        let hasNoSpace = Locked(false)
        self.hasNoSpace = hasNoSpace
        storage = ValueStorage(in: device.folder.url) { data, file in
            if hasNoSpace.value { throw CocoaError(.fileWriteOutOfSpace) }
            try data.write(to: file, options: .atomic)
        }
        try storage.setData(Data("true".utf8), for: .hasFinishedWelcome)
    }

    /// The running app. It is started if necessary, for example by iOS for a refresh in the background.
    var app: AppModel {
        if let process { return process }
        let new = AppModel(services: self) { [device] settings in
            device.makeCore(settings: settings.core, location: .unknown)
        }
        process = new
        return new
    }

    func openApp() {
        isAppOpen = true
        app.enterForeground()
        updateViews()
    }

    func leaveApp() {
        isAppOpen = false
        app.enterBackground()
        updateViews()
    }

    /// Opens a page, or closes it.
    func show(_ page: AppModel.Page?) {
        app.page = page
        updateViews()
    }

    /// Does what SwiftUI does when views appear and disappear. A page does not end the tasks of the tab below it.
    private func updateViews() {
        let tab = isAppOpen ? VisibleTab(tab: app.tab, isMapShown: app.isMapShown) : nil
        if visibleTab?.tab != tab {
            visibleTab?.task?.cancel()
            visibleTab = tab.map { ($0, startTask(of: $0.tab)) }
        }
        let page = isAppOpen ? app.page : nil
        if visiblePage?.page != page {
            visiblePage?.task?.cancel()
            visiblePage = page.map { ($0, startTask(of: $0)) }
        }
        let isSightVisible = isAppOpen && app.isSightShown
        if isSightVisible, sightTask == nil {
            sightTask = startTask { [app] in await app.sight.run() }
        } else if !isSightVisible, let task = sightTask {
            task.cancel()
            sightTask = nil
        }
    }

    private func startTask(of tab: AppModel.Tab) -> Task<Void, Never>? {
        let app = app
        switch tab {
        case .radar where app.isMapShown:
            app.map.resize(to: Self.screenSize)
            return startTask { await app.map.run() }
        case .radar:
            app.scope.resize(to: ScopeLayout.Screen(size: Self.screenSize, topInset: 60, bottomInset: 90))
            return startTask { await app.scope.run() }
        case .today: return startTask { for await _ in app.core.skyConditions() {} }
        case .collection, .friends, .search: return nil
        }
    }

    private func startTask(of page: AppModel.Page) -> Task<Void, Never>? {
        let core = app.core
        switch page {
        case .aircraft(let address): return startTask { for await _ in core.flightDetails(of: address) {} }
        case .airport(let airport): return startTask { for await _ in core.airportBoard(of: airport) {} }
        case .dayPicture:
            return startTask {
                await #expect(throws: Never.self) {
                    _ = try await self.app.dayPicture { _, _ in DayPicture.Texts(date: "", counts: [], facts: []) }
                }
            }
        case .sounds: return startTask { _ = await core.heardAircraft() }
        case .spaceStation: return startTask { for await _ in core.spaceStationForecasts() {} }
        case .photos:
            let photos = app.photos
            // Every photo has a view of its own.
            return startTask {
                repeat {
                    for photo in photos.photos { await photos.loadPreview(of: photo.id) }
                } while (try? await core.environment.clock.sleep(for: 1)) != nil
            }
        case .invitation: return startTask { [app] in _ = try? await app.friends.invitation() }
        case .card, .sighting, .mapFilter, .recordings, .upperAir, .alerts, .settings: return nil
        }
    }

    /// Starts something without waiting for it, like the action of a button.
    @discardableResult
    func startTask(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        app.core.environment.startMainTask(operation)
    }

    // MARK: Time

    /// Runs a test on the simulated main actor.
    nonisolated func run(_ body: @escaping @MainActor @Sendable () async throws -> Void) throws {
        try device.simulation.run { @MainActor in try await body() }
    }

    func wait(_ duration: Seconds) async throws {
        updateViews()
        try await device.simulation.clock.sleep(for: duration)
        updateViews()
    }

    var date: Date { device.simulation.clock.date }

    /// Ends the process at once, as iOS does when it needs the memory.
    nonisolated func killApp() throws {
        device.simulation.killAllTasks()
        try run {
            // A deinitializer would cancel tasks that do not exist any more.
            if let process = self.process { self.killedProcesses.append(process) }
            (self.process, self.isAppOpen, self.backgroundTaskCount) = (nil, false, 0)
            (self.visibleTab, self.visiblePage, self.sightTask) = (nil, nil, nil)
            self.motionUses = []
            self.cameraUseCount = 0
            self.onOpen = { _, _ in }
            self.onFriendsChange = { _ in }
            self.onScopeCall = { _ in }
        }
    }

    /// Opens the app and runs `body` when there is traffic on the map.
    nonisolated func withMap(_ body: @escaping @MainActor @Sendable (MapModel) async throws -> Void) throws {
        try run {
            self.app.showMap()
            self.openApp()
            try await self.wait(10)
            try await body(self.app.map)
        }
        #expect(device.errors.value == [])
    }

    /// What the map shows at the moment.
    var mapSnapshot: MapSnapshot { app.map.snapshot(at: app.clock.now) }

    // MARK: Checks

    /// Whether the app has asked for a refresh in the background since the last call.
    func takeScheduledRefresh() -> Bool {
        defer { isRefreshScheduled = false }
        return isRefreshScheduled
    }

    /// The number of requests to all servers.
    var requestCount: Int { SimulatedNetwork.Server.allCases.reduce(0) { $0 + device.network.requests(to: $1).count } }

    /// Leaves the app and checks that nothing goes on in the background.
    func expectOrderlyExit(sourceLocation: SourceLocation = #_sourceLocation) async throws {
        // The app can also be storing a photo or talking to iCloud.
        let expectedCount = backgroundTaskCount + (app.isInForeground ? 1 : 0)
        leaveApp()
        #expect(backgroundTaskCount == expectedCount, sourceLocation: sourceLocation)
        try await wait(5)
        #expect(backgroundTaskCount == 0, sourceLocation: sourceLocation)
        // A search on the servers can still be running.
        try await wait(60)
        #expect(device.simulation.clock.sleeperCount == 0, sourceLocation: sourceLocation)
        // After a crash, the old process has its databases open here, but not on a real phone.
        if killedProcesses.isEmpty { #expect(try device.areDatabasesClosed, sourceLocation: sourceLocation) }
        #expect(device.network.violations == [], sourceLocation: sourceLocation)
    }
}

extension SimulatedPhone: DeviceServices {
    // MARK: Storage

    func data(for key: StorageKey) throws -> Data? { try storage.data(for: key) }

    @discardableResult
    func setData(_ data: Data, for key: StorageKey) -> Bool {
        do {
            try storage.setData(data, for: key)
            return true
        } catch {
            if !isStorageFull { Issue.record(error, "The app has stored something before it could read it.") }
            return false
        }
    }

    func storeRemainingData() { try? storage.writeRemainingValues() }

    // MARK: Location, network and energy

    var isLocationDenied: Bool { location == .denied }

    func observeLocation(_ onChange: (UserLocation) -> Void) async {
        hasAskedForLocation = true
        // The first position takes a moment.
        guard (try? await device.simulation.clock.sleep(for: 1)) != nil else { return }
        let process = process
        for await location in locations.values where location != .unknown {
            await expectRunning(process)
            onChange(location)
        }
    }

    func currentLocation(timeout: Seconds) async -> UserLocation {
        try? await device.simulation.clock.sleep(for: location == .unknown ? timeout : 1)
        return location
    }

    func observeNetwork(_ onChange: (NetworkState) async -> Void) async {
        let process = process
        for await state in network.values {
            await expectRunning(process)
            await onChange(state)
        }
    }

    func observeEnergySaving(_ onChange: (Bool) -> Void) async {
        let process = process
        for await savesEnergy in savesEnergy.values {
            await expectRunning(process)
            onChange(savesEnergy)
        }
    }

    // MARK: Motion

    var attitude: DeviceAttitude? { motionUses.isEmpty ? nil : heldAttitude }

    func startMotionUpdates(for use: MotionUse) { motionUses.append(use) }

    func stopMotionUpdates(for use: MotionUse) {
        guard let index = motionUses.firstIndex(of: use) else {
            Issue.record("Nobody has started the motion for this.")
            return
        }
        motionUses.remove(at: index)
    }

    // MARK: Camera

    func runCamera(_ onChange: (CameraState) -> Void) async {
        cameraUseCount += 1
        let process = process
        for await state in cameraStates.values {
            await expectRunning(process)
            onChange(state)
            if state == .denied { break }
        }
        cameraUseCount -= 1
    }

    var cameraFieldOfView: Degrees? { zoomedFieldOfView }

    func zoomCamera(by factor: Double) { zoomedFieldOfView /= factor }

    private struct CameraError: Error {}

    func takePicture() async throws -> Data {
        guard cameraUseCount > 0, camera == .on, !isCameraBroken else { throw CameraError() }
        try await device.simulation.clock.sleep(for: 0.4)
        pictureCount += 1
        return Data("original \(pictureCount)".utf8)
    }

    func makePreview(of picture: Data) async throws -> Data {
        previewCount += 1
        if isMemoryFull { throw CocoaError(.fileReadTooLarge) }
        try? await device.simulation.clock.sleep(for: previewDuration)
        return Data("small ".utf8) + picture
    }

    func requestPhotoLibraryPermission() async -> Bool {
        // iOS waits for the answer, no matter whether the task is cancelled.
        while allowsPhotoLibrary == nil {
            await startTask { try? await self.device.simulation.clock.sleep(for: 0.1) }.value
        }
        return allowsPhotoLibrary == true
    }

    func addToPhotoLibrary(_ picture: Data) async throws {
        if isPhotoLibraryFull { throw CocoaError(.fileWriteOutOfSpace) }
        if picture == Self.damagedPicture { throw CocoaError(.fileReadCorruptFile) }
        photoLibrary.append(picture)
    }

    /// Takes a picture while the phone is locked, like the capture extension.
    ///
    /// - Parameter isInLibrary: Whether the extension has already added it to the photo library.
    func takeLockedPicture(
        _ contents: String = "locked",
        secondsAgo age: Seconds = 5,
        details: LockedPicture.Details = LockedPicture.Details(azimuth: 5, elevation: 22, fieldOfView: 15),
        isInLibrary: Bool = false
    ) throws {
        let folder = lockedFolder.appending(path: String(lockedSessionCount))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var picture = try LockedPicture(Data(contents.utf8), takenAt: date - age, details, in: folder)
        if isInLibrary {
            try picture.markAsSaved()
            photoLibrary.append(Data(contents.utf8))
        }
        lockedPictures.append(Data(contents.utf8))
        lockedPictureCount.update { $0 += 1 }
    }

    /// Contains a folder for each time that the user has opened the camera on the Lock Screen.
    private var lockedFolder: URL { device.folder.url.appending(path: "Locked") }

    /// The folders with pictures that the app has not received yet.
    var lockedFolders: [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: lockedFolder.path)) ?? []
        return names.compactMap(Int.init).sorted().map { lockedFolder.appending(path: String($0)) }
    }

    func observeLockedPictures(_ onPicture: (LockedPicture) async throws -> Void) async {
        let process = process
        for await _ in lockedPictureCount.values {
            await expectRunning(process)
            lockedSessionCount += 1
            for folder in lockedFolders {
                let isComplete = await LockedPicture.handOver(from: folder, to: onPicture) { error in
                    device.errors.withLock { $0.append("A picture cannot be received: \(error)") }
                }
                if isComplete { try? FileManager.default.removeItem(at: folder) }
            }
        }
    }

    // MARK: Sound

    func play(_ sound: SoundEffect, volume: Double) {
        playedSounds.append((sound, volume, device.simulation.environment.clock.now))
    }

    func speak(_ call: TrafficCall, units: UnitSystem) async {
        spokenCalls.append(call)
        try? await device.simulation.environment.clock.sleep(for: 6)
    }

    // MARK: Notifications

    func requestNotificationPermission() async -> Bool {
        if !hasAskedForNotifications {
            // The user has to answer.
            try? await device.simulation.clock.sleep(for: 2)
            hasAskedForNotifications = true
        }
        return acceptsNotifications
    }

    private var acceptsNotifications: Bool { hasAskedForNotifications && allowsNotifications }

    func notify(of alerts: [AircraftAlert], units: UnitSystem) async {
        if acceptsNotifications { notifications.append(alerts) }
    }

    func notify(of view: UpcomingView, at date: Date) async {
        if acceptsNotifications { notifiedViews.append(view) }
    }

    func scheduleNotification(for view: UpcomingView, of flight: String, at date: Date) async {
        if acceptsNotifications { lookUpNotification = (view, flight, date) }
    }

    func notify(ofLandingOf flight: FollowedFlight) async {
        if acceptsNotifications { notifiedLandings.append(flight.name) }
    }

    func scheduleNotification(for pass: SpaceStationPass, at date: Date) async {
        if acceptsNotifications { spaceStationNotification = (pass, date) }
    }

    func scheduleNotification(for day: DailyReport, at date: Date) async {
        if acceptsNotifications { dayNotification = (day, date) }
    }

    func removeNotification(of kind: NotificationKind) {
        switch kind {
        case .followedFlight: lookUpNotification = nil
        case .spaceStation: spaceStationNotification = nil
        case .day: dayNotification = nil
        // They appear at once.
        case .alert, .rareType, .handoff: break
        }
    }

    func notify(of handoff: FriendsModel.IncomingHandoff) async {
        try? await device.simulation.clock.sleep(for: 0.1)
        if acceptsNotifications { notifiedHandoffs.append(handoff) }
    }

    // MARK: Search

    func indexCards(_ cards: [CollectionOverview.Entry]) async {
        for card in cards { indexedCards[card.id] = card.state }
    }

    // MARK: Copies of the collection

    var collectionCopies: [String: Data] {
        hasLoadedCopies ? iCloud.cloud.collectionCopies(of: iCloud.user) : [:]
    }

    func setCollectionCopy(_ data: Data?, named name: String) {
        if hasLoadedCopies { iCloud.cloud.setCollectionCopy(data, named: name, of: iCloud.user) }
    }

    func observeCollectionCopies(_ onChange: () async -> Void) async {
        if !hasLoadedCopies {
            await onChange()
            guard (try? await device.simulation.clock.sleep(for: 3)) != nil else { return }
            hasLoadedCopies = true
        }
        let process = process
        for await _ in iCloud.cloud.copyRevision.values {
            await expectRunning(process)
            await onChange()
        }
    }

    // MARK: Friends

    var friendCloud: any FriendCloud { iCloud }

    func startScopeCall(_ scope: SharedScope) async throws {
        if refusesScopeCalls { throw CancellationError() }
        startedScopeCall = scope
    }

    /// The user taps a link to the group of a friend.
    func openInvitation(_ link: URL) async {
        let hasFoundGroup = iCloud.cloud.open(link, as: iCloud.user)
        await onFriendsChange(.invitation(hasFoundGroup ? nil : .unavailable("The group does not exist any more.")))
    }

    // MARK: Live Activities

    var liveActivities: [AircraftAddress] {
        // iOS ends them after eight hours.
        let now = device.simulation.clock.trueDate
        for (aircraft, start) in activityStarts where now.timeIntervalSince(start) > 8 * 3600 {
            activities[aircraft] = nil
        }
        return Array(activities.keys)
    }

    func startLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent) -> Bool {
        // Otherwise, iOS does not start one while the app is in the background.
        guard allowsLiveActivities, isAppOpen || isRunningActivityIntent else { return false }
        activities[aircraft] = content
        activityStarts[aircraft] = device.simulation.clock.trueDate
        return true
    }

    func updateLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent) async {
        activities[aircraft] = content
    }

    func endLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent?) async {
        activities[aircraft] = nil
        endedActivities[aircraft] = content
    }

    /// The user removes the activity from the Lock Screen.
    func dismissLiveActivities() { (activities, activityStarts) = ([:], [:]) }

    // MARK: Background

    func beginBackgroundTask(_: String) -> @MainActor () -> Void {
        backgroundTaskCount += 1
        return { self.backgroundTaskCount -= 1 }
    }

    func scheduleBackgroundRefresh() { isRefreshScheduled = true }

    func reloadWidgets() { widgetReloadCount += 1 }
}

extension Trait where Self == ConditionTrait {
    /// The models of the app run on the main actor.
    static var onSimulatedPhone: Self {
        .enabled(if: Simulation.executesMainActor, "This version of the Swift runtime does not support it.")
    }
}
