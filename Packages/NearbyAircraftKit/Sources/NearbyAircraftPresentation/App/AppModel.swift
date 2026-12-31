import Foundation
import NearbyAircraftCore
import Observation

/// The state of the app, and what happens when the user opens and leaves it.
@MainActor @Observable
public final class AppModel {
    public enum Tab: Hashable, Sendable {
        case radar
        case today
        case collection
        case friends
        case search
    }

    /// A page on top of the tabs.
    public enum Page: Identifiable, Hashable, Sendable {
        case aircraft(AircraftAddress)
        case airport(Atlas.Airport)
        /// Which aircraft are on the map.
        case mapFilter
        case recordings
        /// The card of an aircraft type.
        case card(ShortCode)
        /// - Parameter senders: The names of the friends who have handed the aircraft off.
        case sighting(Sighting, senders: [String])
        case dayPicture
        /// The last photos, and which aircraft are on them.
        case photos
        /// What the user has just heard, and when it will be quiet.
        case sounds
        case upperAir
        /// The next pass, and its way across the sky.
        case spaceStation
        /// The link to the group of the user.
        case invitation
        case alerts
        case settings

        /// The same for all pages. Otherwise, iOS would close the sheet and open it again whenever one page leads to another.
        public var id: Int { 0 }
    }

    /// Why something that the user wanted did not work.
    public enum Problem: Sendable {
        /// The user can only add an aircraft to the collection while it is in view.
        case notInView
        /// An aircraft that the user has seen could not be stored. There is probably no space left.
        case sightingNotStored
        /// The app will forget something that the user has changed when it is terminated. There is probably no space left.
        case changeNotStored
        /// The app only knows what flies above a friend, but the user wanted to see or hear what is above themselves.
        case visitingFriend
        /// The app cannot show the others in the call what flies above the user.
        case scopeNotShown
    }

    // MARK: State

    public var tab = Tab.radar
    /// Whether the first tab shows the map of the world instead of the scope.
    public var isMapShown = false
    public var page: Page? {
        didSet {
            // The sight would cover it.
            if page != nil { isSightShown = false }
            if case .sighting = oldValue, page == nil, introduction == .firstAircraft { introduction = .firstDay }
        }
    }
    /// Whether the user holds the device up to the sky to find an aircraft.
    public var isSightShown = false {
        didSet { if isSightShown { sightTime = clock.now } }
    }
    /// When the user has opened the sight.
    @ObservationIgnored private var sightTime = Timestamp.distantPast
    public var radarSound = RadarSound.nothing
    public var settings: AppSettings { didSet { settingsDidChange(from: oldValue) } }
    /// Whether the latest change of the settings has been stored.
    @ObservationIgnored private var areSettingsStored = true
    /// Whether the user has turned the radar on, and has read why it needs the location. The app does nothing before that.
    public private(set) var hasFinishedWelcome: Bool
    /// `nil` except after the first launch.
    public internal(set) var introduction: Introduction?
    /// When the user has seen the first aircraft on the radar.
    var firstTurnStart: Timestamp?
    /// The one that the introduction shows first.
    public internal(set) var introducedAircraft: AircraftAddress?
    /// Where the device is, even if the user observes another place.
    var location = UserLocation.unknown
    /// The closest aircraft that the user can see. It is highlighted.
    public internal(set) var closestAircraft: AircraftAddress?
    /// The aircraft in the area that the user is waiting for. They are marked on the scope.
    var awaitedAircraft: Set<AircraftAddress> = []
    /// Whether an announcement was turned off again because the user does not allow notifications.
    public var isNotificationPermissionMissing = false
    public var problem: Problem?
    /// The shortest time between two frames, or `nil` for the frame rate of the screen.
    public internal(set) var minimumFrameInterval: Seconds?
    @ObservationIgnored var dataUsage = DataUsage.unrestricted
    /// What is shown on top of everything else for some seconds.
    public internal(set) var announcement: Announcement?
    /// When the user will be reminded that the aircraft of a flight comes into view.
    @ObservationIgnored var reminder: (flight: String, date: Date)?
    /// The number of calls of ``showFollowedFlight()``.
    @ObservationIgnored var followedFlightUpdateCount = 0
    /// The last flight of whose landing the user was told, by the time at which they began to follow it.
    @ObservationIgnored var announcedLanding: Date?
    /// What the user has seen last.
    @ObservationIgnored var latestSighting: (aircraft: AircraftAddress, sighting: Sighting)?
    /// The one that is shown and those that wait for it.
    @ObservationIgnored var pendingAnnouncements: Set<Announcement.ID> = []
    /// `nil` unless the user watches the scope together with others.
    public internal(set) var scopeCall: ScopeCall?
    @ObservationIgnored let scopeCalls = AsyncCurrentValue<ScopeCall?>(nil)

    public let scene: ObservedValue<SkyScene?>
    let surroundingsCoverage: ObservedValue<Coverage>
    public let mapCoverage: ObservedValue<Coverage>
    /// `nil` if the user has no receiver of their own.
    public let receiverStatus: ObservedValue<ReceiverStatus?>
    public let followedFlight: ObservedValue<FollowedFlight?>
    public let alertRules: ObservedValue<[AlertRule]>
    public let alerts: ObservedValue<[AircraftAlert]>
    public let spottedToday: ObservedValue<SpotterLog.Day>
    private let events: ObservedValue<[SkyEvent]>
    let collectionContents: ObservedValue<CollectionContents?>
    let photoCaptions: ObservedValue<[ShortCode: PhotoAlbum.Caption]?>
    public let dailyTargets: ObservedValue<[DailyTarget]>
    let targetPoints: ObservedValue<[LocalDay: Int]>
    let handoffLog: ObservedValue<HandoffLog.Contents>
    let expectedViews: ObservedValue<[UpcomingView]>
    /// `nil` while too few aircraft have measured it.
    public let upperAir: ObservedValue<UpperAir?>
    public let scope: ScopeModel
    public let sight: SightModel
    public let photos: PhotosModel
    public let map: MapModel
    public let search: SearchModel
    public let friends: FriendsModel

    @ObservationIgnored public let core: AircraftCore
    @ObservationIgnored let services: any DeviceServices
    /// Whether everything is known that earlier launches have stored.
    @ObservationIgnored private var isStorageRead: Bool
    /// What runs while the app is in the foreground. The first one is the engine.
    @ObservationIgnored private var foregroundTasks: [Task<Void, Never>] = []
    /// When the user last left the app.
    @ObservationIgnored private var backgroundTime = Timestamp.distantPast
    /// After a longer time in another app, the user expects neither the voice nor the camera.
    private static let maximumPause: Seconds = 600

    public init(services: any DeviceServices, makeCore: (AppSettings) -> AircraftCore) {
        var storedSettings: Data?
        do {
            storedSettings = try services.data(for: .settings)
            isStorageRead = true
        } catch {
            isStorageRead = false
        }
        var failure: String?
        let settings = AppSettings(stored: storedSettings) { failure = $0 }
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
        receiverStatus = ObservedValue(core.receiverStatus, environment)
        followedFlight = ObservedValue(core.follower.flight, environment)
        alertRules = ObservedValue(core.alerts.rules, environment)
        alerts = ObservedValue(core.alerts.alerts, environment)
        spottedToday = ObservedValue(core.spotterLog.today, environment)
        events = ObservedValue(core.events.events, environment)
        collectionContents = ObservedValue(core.collection.contents, environment)
        photoCaptions = ObservedValue(core.photos.captions, environment)
        dailyTargets = ObservedValue(core.dailyTargets.targets, environment)
        targetPoints = ObservedValue(core.dailyTargets.points, environment)
        handoffLog = ObservedValue(core.handoffs.contents, environment)
        expectedViews = ObservedValue(core.expectedViews, environment)
        upperAir = ObservedValue(core.upperAir, environment)
        scope = ScopeModel(core: core, settings: settings)
        sight = SightModel(core: core, services: services, usesCamera: settings.usesCamera)
        photos = PhotosModel(core: core, services: services, sight: sight)
        map = MapModel(core: core, settings: settings)
        search = SearchModel(core: core)
        friends = FriendsModel(core: core, services: services)
        checkLocationPermission()
        friends.onUnstoredChange = { [weak self] in self?.changeWasNotStored() }
        friends.onSynchronization = { [weak self] in await self?.notifyOfHandoffs() }
        services.onOpen = { [weak self] in self?.open($0, for: $1) }
        services.onFriendsChange = { [weak self] in await self?.friendsDidChange($0) }
        services.onScopeCall = { [weak self] in self?.scopeCallDidChange(to: $0) }
    }

    public var clock: CoreClock { core.environment.clock }

    /// The sky above the user, or `nil` while it is not known, for example during the call of a friend who shows theirs.
    public var ownScene: SkyScene? { scene.value.flatMap { core.isOwn($0) ? $0 : nil } }

    /// Returns what the scope shows at a point in time, or `nil` while it is not known where the user is.
    public func scopeSnapshot(at time: Timestamp) -> ScopeSnapshot? {
        let introduced = introduction == .firstAircraft ? introducedAircraft : nil
        let selection = [scopeCall?.scope.selection, introduced].compactMap(\.self)
        return scope.snapshot(at: time, highlighted: closestAircraft, awaited: awaitedAircraft.union(selection))
    }

    /// Returns what the user sees in the sight at a point in time, or `nil` while it is not known how they hold the device.
    public func sightSnapshot(at time: Timestamp) -> SightSnapshot? {
        sight.snapshot(at: time, highlighted: closestAircraft, units: settings.units)
    }

    public func celestialCrossings(in scene: SkyScene, after time: Timestamp) -> [CelestialCrossing] {
        scene.celestialCrossings(after: time, clock).filter { $0.body != .sun || settings.showsSunCrossings }
    }

    /// Whether the user can see an aircraft, or `nil` while it is not known where they are.
    ///
    /// - Parameter sky: `nil` if the weather is unknown.
    public func visualContact(
        with flight: NearbyFlight,
        at time: Timestamp,
        in sky: SkyConditions?
    ) -> VisualContact? {
        core.observedLocation.map { flight.visualContact(from: $0, at: clock.date(of: time), in: sky) }
    }

    /// What happens around the user, or `nil` while it is not known where they are.
    public var nearbyEvents: EventList? {
        core.observedLocation.map { EventList(events.value, around: $0) }
    }

    // MARK: Life cycle

    /// Has to be called before anything else happens. If iOS has launched the app before the user has unlocked the device for the
    /// first time, this reads what was not available then.
    ///
    /// - Returns: `false` if it is still not available.
    @discardableResult
    func readStorage() -> Bool {
        guard !isStorageRead else { return true }
        do {
            settings = AppSettings(stored: try services.data(for: .settings), logError: core.environment.logError)
        } catch {
            return false
        }
        isStorageRead = true
        hasFinishedWelcome = services.value(Bool.self, for: .hasFinishedWelcome) ?? false
        friends.readStorage()
        return true
    }

    var isInForeground: Bool { foregroundTasks.first.map { !$0.isCancelled } ?? false }

    public func finishWelcome() {
        hasFinishedWelcome = true
        introduction = .firstTurn
        services.setValue(true, for: .hasFinishedWelcome)
        enterForeground()
    }

    public func enterForeground() {
        services.storeRemainingData()
        readStorage()
        guard hasFinishedWelcome, !isInForeground else { return }
        if clock.now - backgroundTime > Self.maximumPause {
            radarSound = .nothing
            // Otherwise, the camera would start by itself. A notification may just have opened the sight.
            if sightTime < backgroundTime { isSightShown = false }
            // Until the device knows it again, there must be no alerts and no cards for the place where the user was before.
            location = .unknown
        }
        // Before the first request.
        checkLocationPermission()
        updateLocation()
        startForegroundTasks()
    }

    private func startForegroundTasks() {
        let activities: [@MainActor () async -> Void] = [
            core.run, observeLocation, observeNetwork, observeEnergySaving, updateHighlights, keepFollowedFlightShown,
            allowReminders, postAlerts, keepSpaceStationAnnounced, announceCollectedTypes, keepCardsFindable,
            keepCollectionsJoined, photos.retryOriginals, receiveLockedPictures, photos.keepIdentified,
            announceExpectedViews, announceEvents, announceCrossings, keepFriendsUpToDate, announceHandoffs,
            followScopeCalls, sight.observeMagneticVariation, speakTraffic, playNotes, introduce,
        ]
        let previousTasks = foregroundTasks
        foregroundTasks = activities.enumerated().map { index, activity in
            core.environment.startMainTask {
                // The last run can still be storing something, or iOS waits for the answer to a question. That must not stop the
                // others, so everything only waits for itself.
                if index < previousTasks.count { await previousTasks[index].value }
                if !Task.isCancelled { await activity() }
            }
        }
    }

    public func enterBackground() {
        guard isInForeground else { return }
        for task in foregroundTasks { task.cancel() }
        backgroundTime = clock.now
        // The device terminates an app that has a database in a shared folder open while it is suspended. Closing takes a moment.
        let endBackgroundTask = services.beginBackgroundTask("Close the databases")
        services.storeRemainingData()
        core.environment.startMainTask { [self, foregroundTasks] in
            await foregroundTasks.first?.value
            services.reloadWidgets()
            do {
                try await storeCollectionCopy()
            } catch {
                core.environment.logError("The copy of the collection cannot be stored: \(error)")
            }
            await announceDay()
            await notifyOfHandoffs()
            if await needsBackgroundRefresh() { services.scheduleBackgroundRefresh() }
            for task in foregroundTasks { await task.value }
            endBackgroundTask()
        }
    }

    /// Looks for new alerts and for the followed flight while the user does something else. The device decides how often that
    /// happens.
    public func refreshInBackground() async {
        guard readStorage() else { return services.scheduleBackgroundRefresh() }
        guard await needsBackgroundRefresh() else { return }
        services.scheduleBackgroundRefresh()
        checkLocationPermission()
        updateLocation()
        friends.startSynchronization()
        async let flight: Void = core.follower.refresh()
        await checkTrafficInBackground()
        await flight
        await showFollowedFlight()
        await announceSpaceStation()
        await announceDay()
        // Of all of these, iCloud can take the longest.
        await friends.waitForSynchronization()
    }

    /// Whether there is anything to look for while the app is not open. The widgets have a schedule of their own.
    func needsBackgroundRefresh() async -> Bool {
        let (isFlightKnown, areRulesKnown) = (await core.follower.load(), await core.alerts.load())
        // Before the first unlock of the device, the database is not available. The next refresh may find something.
        guard isFlightKnown, areRulesKnown else { return true }
        let isFollowingFlight = core.follower.flight.value.map { !$0.status.isOver } ?? false
        return isFollowingFlight || !core.alerts.rules.value.isEmpty || settings.announcesSpaceStation
            || settings.announcesNewTypes || settings.announcesDay || friends.hasJoined
    }

    private func checkTrafficInBackground() async {
        guard !core.alerts.rules.value.isEmpty || settings.announcesNewTypes || settings.announcesDay else { return }
        // At the moment, the engine observes the sky above the friend.
        guard !isVisitingFriend else { return }
        do {
            // The device grants about 30 seconds.
            _ = try await core.refresh(for: .alerts(looksAhead: settings.announcesNewTypes), timeout: 20)
            await notify(of: core.alerts.alerts.value)
            await notifyOfExpectedViews()
        } catch is LocationError {
            // Without a location, there is nothing to check.
        } catch {
            core.environment.logError("The refresh in the background has failed: \(error)")
        }
    }

    // MARK: Settings

    func changeWasNotStored() {
        // With Siri, the user can change something without opening the app. Later, they would not know what this is about.
        if isInForeground { problem = .changeNotStored }
    }

    private func settingsDidChange(from old: AppSettings) {
        guard settings != old else { return }
        let wereSettingsStored = areSettingsStored
        areSettingsStored = services.setValue(settings, for: .settings)
        // The user types some of the settings, and does not want to read this again after every letter.
        if !areSettingsStored, wereSettingsStored { changeWasNotStored() }
        core.setSettings(settings.core)
        scope.units = settings.units
        if settings.core.radius != old.core.radius, visitedArea == nil { resetScopeRange() }
        sight.usesCamera = settings.usesCamera
        map.filter = settings.mapFilter
        map.includesGroundTraffic = settings.core.includesGroundTraffic
        if settings.core.fixedLocation != old.core.fixedLocation {
            moveMapToUser()
            // The reminder belongs to the old place, and the user may close the app right after this.
            core.environment.startMainTask { await self.showFollowedFlight() }
        }
        if settings.announcesSpaceStation != old.announcesSpaceStation {
            core.environment.startMainTask { await self.announcesSpaceStationDidChange() }
        }
        if settings.announcesNewTypes, !old.announcesNewTypes {
            core.environment.startMainTask { await self.requestNotificationPermission() }
        }
        if settings.announcesDay != old.announcesDay {
            core.environment.startMainTask { await self.announcesDayDidChange() }
        }
    }
}
