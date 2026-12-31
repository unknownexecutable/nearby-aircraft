import Foundation

/// Observes the air traffic around the user and anywhere else on the map. "Around the user" means around
/// ``observedLocation``, which can also be a place that the user has chosen.
///
/// The app creates one instance, calls ``run()`` while it is in the foreground, and observes the published values. The
/// setters return at once and can be called for every frame of a gesture, because only the latest value counts.
public final class AircraftCore: Sendable {
    public let environment: CoreEnvironment

    // MARK: Results

    /// The traffic around the user, or `nil` while the location or the traffic is unknown.
    package let scene = AsyncCurrentValue<SkyScene?>(nil)
    /// The traffic on the map, or `nil` if no map is visible.
    package let mapPicture = AsyncCurrentValue<MapPicture?>(nil)
    /// All aircraft that are known at the moment.
    package var tracks: AsyncCurrentValue<TrackSnapshot> { trackStore.snapshots }
    /// The shores, roads and lakes around the user.
    package var baseMap: AsyncCurrentValue<BaseMap?> { baseMapLoader.baseMap }
    /// How complete the traffic around the user is.
    package var surroundingsCoverage: AsyncCurrentValue<Coverage> { poller.surroundingsCoverage }
    /// How complete the traffic on the map is.
    package var mapCoverage: AsyncCurrentValue<Coverage> { poller.mapCoverage }
    /// `nil` if the user has no receiver of their own.
    package var receiverStatus: AsyncCurrentValue<ReceiverStatus?> { receiver.status }

    public let alerts: AlertCenter
    public let spotterLog: SpotterLog
    public let collection: AircraftCollection
    public let photos: PhotoAlbum
    package let pictures: PictureStore
    public let dailyTargets: DailyTargets
    package let handoffs: HandoffLog
    let routes: RouteService
    let lookout: Lookout
    /// The aircraft that the user is waiting for, before they come into view. The next one is first.
    package var expectedViews: AsyncCurrentValue<[UpcomingView]> { lookout.expectedViews }
    package var upperAir: AsyncCurrentValue<UpperAir?> { lookout.upperAir }
    public let recorder: TrafficRecorder
    public let events: EventWatcher
    public let follower: FlightFollower

    // MARK: Parts

    let inputs: AsyncCurrentValue<CoreInputs>
    private let mapRequest = AsyncCurrentValue<MapRequest?>(nil)
    private let userData: Database
    let cache: Database
    private let recording: Database
    private let photoData: Database
    private var databases: [Database] { [userData, cache, recording, photoData] }
    let gateway: RequestGateway
    let feeds: FeedPool
    let trackStore = TrackStore()
    private let poller: AreaPoller
    private let receiver: ReceiverPoller
    let baseMapLoader: BaseMapLoader

    /// The app and its widget extension have to use the same folders, which must exist.
    ///
    /// - Parameters:
    ///   - folder: For what the user cannot get back. It should be part of the backup of the device.
    ///   - cacheFolder: For everything else. iOS may empty it when the storage is full.
    ///   - transport: Sends the requests to the servers.
    public init(
        folder: URL,
        cacheFolder: URL,
        transport: any HTTPTransport,
        settings: CoreSettings,
        environment: CoreEnvironment
    ) {
        func database(_ name: String, in folder: URL, _ schema: String, keepsBackup: Bool = false) -> Database {
            Database(
                path: folder.appending(path: name).path(percentEncoded: false),
                schema: [schema],
                keepsBackup: keepsBackup,
                executor: environment.executor
            )
        }
        let userSchema = [
            SQLiteConnection.valueTable, SpotterLog.schema, AircraftCollection.schema, DailyTargets.schema,
        ].joined(separator: ";")
        userData = database("user.sqlite", in: folder, userSchema, keepsBackup: true)
        cache = database("cache.sqlite", in: cacheFolder, SQLiteConnection.gatewayTables)
        let recordingSchema = SQLiteConnection.valueTable + ";" + TrafficRecorder.schema
        recording = database("recording.sqlite", in: cacheFolder, recordingSchema)
        // They would make the daily backup of the other data slow, and the user has the originals.
        photoData = database("photos.sqlite", in: folder, PhotoAlbum.schema)

        let inputs = AsyncCurrentValue(CoreInputs(settings: settings))
        self.inputs = inputs
        self.environment = environment
        gateway = RequestGateway(transport: transport, environment: environment, cache: cache)
        feeds = FeedPool(gateway, environment: environment)
        poller = AreaPoller(feeds: feeds, tracks: trackStore, environment: environment)
        receiver = ReceiverPoller(
            address: settings.receiverAddress,
            transport: transport,
            tracks: trackStore,
            connections: gateway.connections,
            environment: environment
        )
        baseMapLoader = BaseMapLoader(BaseMapSource(gateway))
        alerts = AlertCenter(database: userData, environment: environment)
        spotterLog = SpotterLog(database: userData, environment: environment)
        collection = AircraftCollection(database: userData, environment: environment)
        photos = PhotoAlbum(database: photoData, environment: environment)
        pictures = PictureStore(folder: folder.appending(path: "Pictures", directoryHint: .isDirectory))
        dailyTargets = DailyTargets(database: userData, environment: environment)
        handoffs = HandoffLog(database: userData, environment: environment)
        routes = RouteService(gateway: gateway)
        lookout = Lookout(
            feeds: feeds,
            routes: routes,
            collection: collection,
            dailyTargets: dailyTargets,
            environment: environment
        )
        follower = FlightFollower(
            feeds: feeds,
            routes: routes,
            tracks: trackStore,
            database: userData,
            environment: environment
        )
        let recordedHours = { @Sendable in inputs.value.settings.recordedHours }
        recorder = TrafficRecorder(
            database: recording,
            tracks: trackStore,
            environment: environment,
            recordedHours: recordedHours
        )
        events = EventWatcher(
            database: recording,
            tracks: trackStore,
            environment: environment,
            recordedHours: recordedHours
        )
    }

    // MARK: Inputs

    package func setSettings(_ settings: CoreSettings) { updateInputs { $0.settings = settings } }

    package func setLocation(_ location: UserLocation) {
        // Within some hundred feet, the sky looks the same.
        if let old = self.location.coordinate, let new = location.coordinate, old.distance(to: new) < 0.05 { return }
        updateInputs { $0.location = location }
    }

    func updateInputs(_ change: (inout CoreInputs) -> Void) {
        inputs.updateIfChanged(change)
        receiver.address.updateIfChanged { [inputs] in $0 = inputs.value.settings.receiverAddress }
        poller.request.updateIfChanged { [inputs] request in
            // Another thread can change the inputs at the same time. Reading them here ensures that the last change wins.
            let inputs = inputs.value
            request.isLocationDenied = inputs.location == .denied
            request.surroundings = inputs.surroundings.map { area in
                // Small movements of the user need no new queries.
                CoverageArea(center: CoarseCoordinate(area.center).coordinate, radius: area.radius)
            }
        }
    }

    /// The location of the user, even while the engine observes a fixed place.
    package var location: UserLocation { inputs.value.location }

    /// Where the engine observes the sky, or `nil` if it does not know where the user is.
    package var observedLocation: Coordinate? { inputs.value.observedLocation }

    /// The place whose aircraft the user collects, even while they visit the surroundings of a friend.
    package var ownLocation: Coordinate? { inputs.value.ownLocation }

    /// The sky above the user, or `nil` if there is only the one above a friend or above the last place yet. Everything that the user
    /// can see, hear or collect is in this one.
    package var ownScene: SkyScene? { scene.value.flatMap { isOwn($0) ? $0 : nil } }

    package func isOwn(_ scene: SkyScene) -> Bool {
        // The user can have moved a little since then.
        ownLocation.map { scene.area.center.distance(to: $0) < 1 } ?? false
    }

    /// - Parameter area: The surroundings of a friend, or `nil` for those of the user.
    package func visit(_ area: CoverageArea?) { updateInputs { $0.visitedArea = area } }

    /// - Parameter request: `nil` if no map is visible.
    package func setMapRequest(_ request: MapRequest?) {
        mapRequest.sendIfChanged(request)
        poller.request.updateIfChanged { $0.viewport = request?.viewport }
    }

    package func setDataUsage(_ dataUsage: DataUsage) { poller.request.updateIfChanged { $0.dataUsage = dataUsage } }

    /// Has to be called when the device is online again. Everything that could not be loaded is then loaded at once.
    package func deviceDidConnect() async { await gateway.deviceDidConnect() }

    /// Deletes the recorded traffic and everything that has been noticed in it.
    public func eraseRecording() async throws {
        try await events.erase()
        try await recorder.erase()
    }

    // MARK: Life cycle

    /// Keeps everything up to date until the task is cancelled. iOS must not suspend the app before this returns.
    package func run() async {
        for database in databases { await database.resume() }
        await trackStore.removeExpiredTracks(at: environment.clock.now)
        // Before the first request. What reveals a location can only be deleted later if the location is stored as well.
        await saveOrForgetLocation()
        await withDiscardingTaskGroup { group in
            group.addTask { await self.poller.run() }
            group.addTask { await self.receiver.run { self.poller.request.value.dataUsage } }
            group.addTask { await self.removeExpiredTracks() }
            group.addTask { await self.updateSurroundings() }
            group.addTask { await self.updateMapPicture() }
            group.addTask { await self.updateBaseMap() }
            group.addTask { await self.observeLocation() }
            group.addTask { await self.follower.run() }
            group.addTask { await self.recorder.run() }
            group.addTask { await self.events.run() }
            group.addTask { await self.alerts.load() }
            group.addTask { await self.spotterLog.load() }
            group.addTask { await self.collection.load() }
            group.addTask { await self.photos.load() }
            group.addTask { await self.dailyTargets.load() }
            group.addTask { await self.handoffs.load() }
            group.addTask { await self.lookout.run(self.inputs) { self.poller.request.value.dataUsage } }
        }
        await finish()
    }

    /// What the surroundings are loaded for while the app is not open.
    package enum RefreshPurpose: Sendable {
        /// The user waits for the answer to a question.
        case question
        /// A picture that is shown for some minutes. It needs the base map, and has to know which aircraft are turning.
        case widget
        /// Only a process that also notifies the user may look for alerts.
        ///
        /// - Parameter looksAhead: Whether to look for aircraft that the user is waiting for in a larger area.
        case alerts(looksAhead: Bool)
    }

    /// Loads the surroundings of the user once.
    ///
    /// - Parameter timeout: How long this may take.
    /// - Throws: ``LocationError``, ``FeedError``, or ``TimeoutError`` if no server has responded in time.
    package func refresh(for purpose: RefreshPurpose, timeout: Seconds) async throws -> SkyScene {
        // Closing the databases takes a moment.
        let deadline = environment.clock.now + timeout - 2
        for database in databases { await database.resume() }
        let scene: SkyScene
        do {
            scene = try await loadScene(for: purpose, before: deadline)
            if case .alerts = purpose {
                await alerts.check(trackStore.snapshot, near: observedLocation, isUserWatching: false)
            }
        } catch {
            await finish()
            throw error
        }
        await finish()
        return scene
    }

    private func loadScene(for purpose: RefreshPurpose, before deadline: Timestamp) async throws -> SkyScene {
        if observedLocation == nil { await useLastKnownLocation() }
        guard let area = inputs.value.surroundings else {
            throw location == .denied ? LocationError.denied : LocationError.unknown
        }
        // Before the first request, as in ``run()``.
        await saveOrForgetLocation()
        let clock = environment.clock
        let (isForWidget, looksAhead) =
            switch purpose {
            case .question: (false, false)
            case .widget: (true, false)
            case .alerts(let looksAhead): (false, looksAhead)
            }
        let radius = looksAhead ? Lookout.radius : Int(min(AreaPlan.maximumRadius, area.radius + 50))
        let query = FeedQuery.around(CoarseCoordinate(area.center), radius: radius)

        async let baseMap: Void? = try? environment.withTimeout(deadline - clock.now) {
            if isForWidget { await self.loadBaseMap(of: area) }
        }
        // At home, it responds sooner than any server. Elsewhere, nobody should wait for it.
        async let hasOwnTraffic: Bool? = try? environment.withTimeout(1.5) {
            isForWidget ? false : await self.receiver.loadOnce()
        }
        var scan: TrafficScan?
        var failure: (any Error)?
        do {
            let new = try await environment.withTimeout(deadline - clock.now) {
                try await self.feeds.scan(query, priority: .immediate)
            }
            await trackStore.ingest(new)
            scan = new
        } catch {
            guard await hasOwnTraffic == true else { throw error }
            failure = error
        }
        _ = await hasOwnTraffic
        if isForWidget {
            // A second scan shows which aircraft are turning. It is not essential.
            try? await environment.withTimeout(deadline - clock.now) {
                try await clock.sleep(for: 3)
                await self.trackStore.ingest(try await self.feeds.scan(query, priority: .routine))
            }
        }
        _ = await baseMap
        guard let scene = await updateScene(from: trackStore.snapshot) else { throw LocationError.unknown }
        // The receiver can be far away from the place that the user has chosen.
        if let failure, scene.flights.isEmpty { throw failure }
        if looksAhead, let scan {
            // What has not been found out in time is missing.
            try? await environment.withTimeout(deadline - clock.now) {
                await self.lookout.update(from: scan, around: area.center)
            }
        }
        return scene
    }

    /// Stores what is only in memory, and closes the databases.
    private func finish() async {
        await alerts.finish()
        await saveOrForgetLocation()
        await backUpUserData()
        for database in databases { await database.suspend() }
    }

    private func backUpUserData() async {
        let (key, date) = ("lastBackup", environment.clock.date)
        do {
            let lastBackup = try await userData.read { try $0.value(Date.self, for: key) }
            guard abs(lastBackup?.timeIntervalSince(date) ?? .infinity) > 86_400 else { return }
            try await userData.backUp()
            try await userData.write { try $0.setValue(date, for: key) }
        } catch {
            environment.logError("The backup has failed: \(error)")
        }
    }

    // MARK: Traffic

    /// Without a connection there are no scans, which would also remove old tracks.
    private func removeExpiredTracks() async {
        // The only possible error is the cancellation.
        while (try? await environment.clock.sleep(for: 60)) != nil {
            await trackStore.removeExpiredTracks(at: environment.clock.now)
        }
    }

    private func updateSurroundings() async {
        while !Task.isCancelled {
            let (inputsNumber, snapshot) = (inputs.revision.number, trackStore.snapshots.revision)
            if snapshot.number > 0 {
                await updateScene(from: snapshot.value)
                await alerts.check(snapshot.value, near: ownLocation)
            }
            await environment.waitForChange(
                of: inputs,
                after: inputsNumber,
                or: trackStore.snapshots,
                after: snapshot.number
            )
        }
    }

    @discardableResult
    private func updateScene(from snapshot: TrackSnapshot) async -> SkyScene? {
        let inputs = inputs.value
        guard let surroundings = inputs.surroundings else {
            if scene.value != nil { scene.send(nil) }
            return nil
        }
        let new = SkyScene(
            of: snapshot,
            in: surroundings,
            at: environment.clock.now,
            includesGroundTraffic: inputs.settings.includesGroundTraffic,
            previous: scene.value
        )
        scene.send(new)
        guard inputs.visitedArea == nil else { return new }
        await spotterLog.record(new)
        await collection.record(new)
        await dailyTargets.record(new, seenTypes: collection.contents.value?.seenTypes ?? [])
        return new
    }

    private func updateMapPicture() async {
        while !Task.isCancelled {
            let (request, snapshot) = (mapRequest.revision, trackStore.snapshots.revision)
            let (now, current) = (environment.clock.now, mapPicture.value)
            if let request = request.value {
                if current?.isCurrent(for: request, snapshot.value, at: now) != true {
                    mapPicture.send(MapPicture(for: request, of: snapshot.value, at: now, previous: current))
                }
            } else if current != nil {
                mapPicture.send(nil)
            }
            await environment.waitForChange(
                of: mapRequest,
                after: request.number,
                or: trackStore.snapshots,
                after: snapshot.number,
                timeout: MapPicture.validity
            )
        }
    }

    private func updateBaseMap() async {
        while !Task.isCancelled {
            let (inputs, connection) = (inputs.revision, gateway.connections.revision.number)
            if let surroundings = inputs.value.surroundings { await loadBaseMap(of: surroundings) }
            // Parts that could not be loaded are due again after some minutes.
            await environment.waitForChange(
                of: self.inputs,
                after: inputs.number,
                or: gateway.connections,
                after: connection,
                timeout: 240
            )
        }
    }

    private func loadBaseMap(of area: CoverageArea) async {
        await baseMapLoader.load(for: area) { [inputs] in Task.isCancelled ? nil : inputs.value.surroundings }
    }
}
