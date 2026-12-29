import Foundation
import NearbyAircraftCore
import Observation

/// The state of the app, and what happens when the user opens and leaves it.
@MainActor @Observable
public final class AppModel {
    public enum Tab: Hashable, Sendable {
        case map
        case nearby
        case alerts
        case log
        case search
    }

    /// A page on top of the tabs.
    public enum Page: Identifiable, Hashable, Sendable {
        case aircraft(AircraftAddress)
        case airport(Atlas.Airport)
        case settings

        public var id: Self { self }
    }

    // MARK: State

    public var tab = Tab.map
    public var page: Page?
    public var settings: AppSettings { didSet { settingsDidChange(from: oldValue) } }
    /// Whether the user has read why the app needs the location. The app does nothing before that.
    public private(set) var hasFinishedWelcome: Bool
    /// Where the device is, even if the user observes another place.
    var location = UserLocation.unknown
    /// The closest aircraft that the user can see. It is highlighted.
    public internal(set) var closestAircraft: AircraftAddress?
    /// Whether the announcement of the Space Station was turned off again because the user does not allow notifications.
    public var isSpaceStationPermissionMissing = false

    public let scene: ObservedValue<SkyScene?>
    let surroundingsCoverage: ObservedValue<Coverage>
    public let mapCoverage: ObservedValue<Coverage>
    public let followedFlight: ObservedValue<FollowedFlight?>
    public let alertRules: ObservedValue<[AlertRule]>
    public let alerts: ObservedValue<[AircraftAlert]>
    public let spottedToday: ObservedValue<SpotterLog.Day>
    public let map: MapModel
    public let search: SearchModel

    @ObservationIgnored public let core: AircraftCore
    @ObservationIgnored let services: any DeviceServices
    /// Runs while the app is in the foreground.
    @ObservationIgnored private var foregroundTask: Task<Void, Never>?

    public init(services: any DeviceServices, makeCore: (AppSettings) -> AircraftCore) {
        var failure: String?
        let settings = AppSettings(stored: services.data(for: .settings)) { failure = $0 }
        let core = makeCore(settings)
        let environment = core.environment
        if let failure { environment.logError(failure) }
        self.services = services
        self.settings = settings
        self.core = core
        hasFinishedWelcome = services.value(Bool.self, for: .hasFinishedWelcome) ?? false
        scene = ObservedValue(core.scene, environment)
        surroundingsCoverage = ObservedValue(core.surroundingsCoverage, environment)
        mapCoverage = ObservedValue(core.mapCoverage, environment)
        followedFlight = ObservedValue(core.follower.flight, environment)
        alertRules = ObservedValue(core.alerts.rules, environment)
        alerts = ObservedValue(core.alerts.alerts, environment)
        spottedToday = ObservedValue(core.spotterLog.today, environment)
        map = MapModel(core: core, settings: settings)
        search = SearchModel(core: core)
        checkLocationPermission()
        services.onOpen = { [weak self] in self?.open($0) }
    }

    public var clock: CoreClock { core.environment.clock }

    // MARK: Life cycle

    var isInForeground: Bool { foregroundTask.map { !$0.isCancelled } ?? false }

    public func finishWelcome() {
        hasFinishedWelcome = true
        services.setValue(true, for: .hasFinishedWelcome)
        enterForeground()
    }

    public func enterForeground() {
        guard hasFinishedWelcome, !isInForeground else { return }
        // Before the first request.
        checkLocationPermission()
        updateLocation()
        let previousTask = foregroundTask
        foregroundTask = core.environment.startMainTask {
            // The engine may still be storing its data from the last time.
            await previousTask?.value
            await withDiscardingTaskGroup { group in
                group.addTask { await self.core.run() }
                group.addTask { await self.observeLocation() }
                group.addTask { await self.observeNetwork() }
                group.addTask { await self.updateClosestAircraft() }
                group.addTask { await self.updateLiveActivities() }
                group.addTask { await self.postAlerts() }
                group.addTask { await self.keepSpaceStationAnnounced() }
            }
        }
    }

    public func enterBackground() {
        guard let foregroundTask, !foregroundTask.isCancelled else { return }
        foregroundTask.cancel()
        // The device terminates an app that has a database in a shared folder open while it is suspended. Closing takes a moment.
        let endBackgroundTask = services.beginBackgroundTask()
        core.environment.startMainTask { [self] in
            await foregroundTask.value
            services.reloadWidgets()
            if await needsBackgroundRefresh() { services.scheduleBackgroundRefresh() }
            endBackgroundTask()
        }
    }

    /// Looks for new alerts and for the followed flight while the user does something else. The device decides how often that
    /// happens.
    public func refreshInBackground() async {
        guard await needsBackgroundRefresh() else { return }
        services.scheduleBackgroundRefresh()
        checkLocationPermission()
        updateLocation()
        async let flight: Void = core.follower.refresh()
        await checkAlertsInBackground()
        await flight
        await updateLiveActivity()
        await announceSpaceStation()
    }

    /// Whether there is anything to look for while the app is not open. The widgets have a schedule of their own.
    private func needsBackgroundRefresh() async -> Bool {
        let (isFlightKnown, areRulesKnown) = (await core.follower.load(), await core.alerts.load())
        // Before the first unlock of the device, the database is not available. The next refresh may find something.
        guard isFlightKnown, areRulesKnown else { return true }
        let isFollowingFlight = core.follower.flight.value.map { !$0.status.isOver } ?? false
        return isFollowingFlight || !core.alerts.rules.value.isEmpty || settings.announcesSpaceStation
    }

    private func checkAlertsInBackground() async {
        guard !core.alerts.rules.value.isEmpty else { return }
        do {
            // The device grants about 30 seconds.
            _ = try await core.refresh(for: .alerts, timeout: 20)
            await notify(of: core.alerts.alerts.value)
        } catch is LocationError {
            // Without a location, there is nothing to check.
        } catch {
            core.environment.logError("The refresh in the background has failed: \(error)")
        }
    }

    // MARK: Settings

    private func settingsDidChange(from old: AppSettings) {
        guard settings != old else { return }
        services.setValue(settings, for: .settings)
        core.setSettings(settings.core)
        map.filter = settings.mapFilter
        map.includesGroundTraffic = settings.core.includesGroundTraffic
        if settings.core.fixedLocation != old.core.fixedLocation { moveMapToUser() }
        if settings.announcesSpaceStation != old.announcesSpaceStation {
            core.environment.startMainTask { await self.announcesSpaceStationDidChange() }
        }
    }
}
