import Foundation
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
    var allowsNotifications = true
    var allowsLiveActivities = true
    var storage: [StorageKey: Data] = [:]

    // MARK: What the app has done

    private(set) var hasAskedForLocation = false
    private(set) var hasAskedForNotifications = false
    /// The alerts in each notification.
    private(set) var notifications: [[AircraftAlert]] = []
    var notifiedAlerts: [AircraftAlert] { notifications.flatMap(\.self) }
    private(set) var spaceStationNotification: (pass: SpaceStationPass, date: Date)?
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
    private var killedProcesses: [AppModel] = []
    private var isAppOpen = false
    /// The tab and the page that are visible, and the tasks of their views.
    private var visibleTab: (tab: AppModel.Tab, task: Task<Void, Never>?)?
    private var visiblePage: (page: AppModel.Page, task: Task<Void, Never>?)?
    var onOpen: (URL) -> Void = { _ in }

    static let screenSize = CGSize(width: 402, height: 874)

    /// - Parameter sky: The default is random traffic around the user.
    nonisolated init(
        seed: UInt64 = 1,
        location: UserLocation = .known(.sanFrancisco),
        sky: SimulatedSky = SimulatedSky(count: 60, around: .sanFrancisco, radius: 60, seed: 3)
    ) throws {
        device = try TestDevice(seed: seed, sky: sky)
        locations = AsyncCurrentValue(location)
        storage = [.hasFinishedWelcome: Data("true".utf8)]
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
        let tab = isAppOpen ? app.tab : nil
        if visibleTab?.tab != tab {
            visibleTab?.task?.cancel()
            visibleTab = tab.map { ($0, startTask(of: $0)) }
        }
        let page = isAppOpen ? app.page : nil
        if visiblePage?.page != page {
            visiblePage?.task?.cancel()
            visiblePage = page.map { ($0, startTask(of: $0)) }
        }
    }

    private func startTask(of tab: AppModel.Tab) -> Task<Void, Never>? {
        let app = app
        switch tab {
        case .map:
            app.map.resize(to: Self.screenSize)
            return startTask { await app.map.run() }
        case .nearby: return startTask { for await _ in app.core.skyConditions() {} }
        case .alerts, .log, .search: return nil
        }
    }

    private func startTask(of page: AppModel.Page) -> Task<Void, Never>? {
        let core = app.core
        switch page {
        case .aircraft(let address): return startTask { for await _ in core.flightDetails(of: address) {} }
        case .airport(let airport): return startTask { for await _ in core.airportBoard(of: airport) {} }
        case .settings: return nil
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
            (self.visibleTab, self.visiblePage) = (nil, nil)
            self.onOpen = { _ in }
        }
    }

    /// Opens the app and runs `body` when there is traffic on the map.
    nonisolated func withMap(_ body: @escaping @MainActor @Sendable (MapModel) async throws -> Void) throws {
        try run {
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
        let isRunning = app.isInForeground
        leaveApp()
        #expect(backgroundTaskCount == (isRunning ? 1 : 0), sourceLocation: sourceLocation)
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

    func data(for key: StorageKey) -> Data? { storage[key] }

    func setData(_ data: Data, for key: StorageKey) { storage[key] = data }

    // MARK: Location and network

    var isLocationDenied: Bool { location == .denied }

    func observeLocation(_ onChange: (UserLocation) -> Void) async {
        hasAskedForLocation = true
        // The first position takes a moment.
        guard (try? await device.simulation.clock.sleep(for: 1)) != nil else { return }
        for await location in locations.values where location != .unknown { onChange(location) }
    }

    func currentLocation(timeout: Seconds) async -> UserLocation {
        try? await device.simulation.clock.sleep(for: location == .unknown ? timeout : 1)
        return location
    }

    func observeNetwork(_ onChange: (NetworkState) async -> Void) async {
        for await state in network.values { await onChange(state) }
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

    func scheduleNotification(for pass: SpaceStationPass, at date: Date) async {
        if acceptsNotifications { spaceStationNotification = (pass, date) }
    }

    func removeSpaceStationNotification() { spaceStationNotification = nil }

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
        // iOS does not start one while the app is in the background.
        guard allowsLiveActivities, isAppOpen else { return false }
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

    func beginBackgroundTask() -> @MainActor () -> Void {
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
