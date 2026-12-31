import Foundation
import NearbyAircraftCore
import Observation

/// What the map shows, and what the user does with it.
@MainActor @Observable
public final class MapModel {
    /// An airline or a type from the search. It takes the place of the filter in the settings until the user removes it.
    public struct SearchFilter: Sendable, Equatable {
        public let name: String
        let filter: TrackFilter

        init(_ airline: Atlas.Airline) {
            var filter = TrackFilter()
            filter.airlines = [airline.icao]
            (name, self.filter) = (airline.name, filter)
        }

        init(type: ShortCode) {
            var filter = TrackFilter()
            filter.types = [NamePattern(type.string)]
            (name, self.filter) = (type.string, filter)
        }
    }

    private enum Focus {
        /// The location of the user is not known yet. Traffic for another place would only cost requests.
        case undecided
        /// The location is not available. The map shows something else until that changes.
        case elsewhere
        /// The map stays around the user until they move it.
        case user
        case chosenPlace
    }

    private(set) var camera = MapCamera(MapModel.world(size: .zero))
    /// Whether the map itself moves. Otherwise, the aircraft need fewer frames per second.
    private(set) var isMoving = false
    public private(set) var selection: AircraftAddress?
    /// `nil` while the map is live.
    public private(set) var playback: PlaybackModel?
    var filter: TrackFilter { didSet { requestTraffic() } }
    public var searchFilter: SearchFilter? { didSet { requestTraffic() } }
    var includesGroundTraffic: Bool { didSet { requestTraffic() } }
    /// See ``AppModel/minimumFrameInterval``.
    var minimumFrameInterval: Seconds?
    public let picture: ObservedValue<MapPicture?>

    private var background: MapBackground?
    private var baseMap: BaseMap?
    /// The path of the selected aircraft in the last half hour.
    private var trail: [HistoryPoint] = []

    @ObservationIgnored private let core: AircraftCore
    @ObservationIgnored private var backgroundTask: Task<Void, Never>?
    @ObservationIgnored private var motionTask: Task<Void, Never>?
    /// The number of calls of ``run()`` that have not returned. If the map disappears only for a moment, the old one ends after
    /// the new one has begun.
    @ObservationIgnored private var viewCount = 0 { didSet { requestTraffic() } }
    @ObservationIgnored private var focus = Focus.undecided
    /// What to show as soon as the size of the map is known.
    @ObservationIgnored private var pendingArea: CoverageArea?

    /// On a map of a larger area, the roads would hide everything else.
    private static let maximumMilesPerPointWithBaseMap = 0.3

    init(core: AircraftCore, settings: AppSettings) {
        self.core = core
        filter = settings.mapFilter
        includesGroundTraffic = settings.core.includesGroundTraffic
        picture = ObservedValue(core.mapPicture, core.environment)
    }

    /// The Atlantic is in the center, between two continents with a lot of traffic.
    private static func world(size: CGSize) -> MapViewport {
        MapViewport(center: Coordinate(clampingLatitude: 30, longitude: -40), pointsPerDegree: 1, size: size)
    }

    private var clock: CoreClock { core.environment.clock }
    private var now: Timestamp { clock.now }

    /// The latest state of the selected aircraft, or `nil` if it is no longer received. It is not observable.
    public var selectedTrack: Track? { selection.flatMap { core.tracks.value[$0] } }

    /// Whether the map moves with the selected aircraft.
    public var isSelectionCentered: Bool { selection != nil && camera.followedAircraft == selection }

    /// Where the map comes to rest.
    public var viewport: MapViewport { camera.destination(at: now) }

    // MARK: Appearance

    /// Keeps the map up to date while it is visible.
    public func run() async {
        viewCount += 1
        await withDiscardingTaskGroup { group in
            group.addTask { await self.followPictures() }
            group.addTask { await self.updateBaseMap() }
        }
        viewCount -= 1
        // Otherwise, a recording would go on without anybody seeing it.
        if viewCount == 0 { playback?.isPlaying = false }
    }

    private func followPictures() async {
        for await picture in core.mapPicture.values {
            if let picture, camera.followedAircraft != nil {
                camera.update(with: picture, at: now)
                requestTraffic()
                loadBackground()
            }
            guard let selection else { continue }
            let trail = await core.history(of: selection)
            // The user can have selected another aircraft in the meantime.
            if selection == self.selection { self.trail = trail }
        }
    }

    private func updateBaseMap() async {
        for await map in core.baseMap.values { baseMap = map }
    }

    public func resize(to size: CGSize) {
        camera.resize(to: size, at: now)
        if let area = pendingArea {
            pendingArea = nil
            show(area, isAnimated: false)
        }
        viewportDidChange()
    }

    // MARK: Gestures

    /// Has to be called when a finger touches the map.
    public func stop() {
        guard camera.endOfMotion(at: now) != nil else { return }
        // On its way to the user, the map would jump to them with the next location.
        focus = .chosenPlace
        camera.stop(at: now)
        // Until now, everything was for the place where the map would have come to rest.
        viewportDidChange()
    }

    public func pan(by translation: CGSize) { moveCamera { $0.pan(by: translation, at: now) } }

    public func endPan(with velocity: CGSize) { moveCamera { $0.glide(with: velocity, at: now) } }

    public func zoom(by factor: Double, around anchor: CGPoint) {
        moveCamera { $0.zoom(by: factor, around: anchor, at: now) }
    }

    public func zoomIn(at point: CGPoint, isAnimated: Bool) {
        moveCamera { $0.zoomIn(around: point, at: now, isAnimated: isAnimated) }
    }

    private func moveCamera(_ move: (inout MapCamera) -> Void) {
        focus = .chosenPlace
        var camera = camera
        move(&camera)
        self.camera = camera
        viewportDidChange()
    }

    /// Selects the aircraft at a point on the screen. Returns the airport there if there is no aircraft.
    public func select(at point: CGPoint) -> Atlas.Airport? {
        let snapshot = snapshot(at: now)
        select(snapshot.frame?.symbol(at: point)?.id)
        return selection == nil ? snapshot.places.airport(at: point) : nil
    }

    public func select(_ address: AircraftAddress?) {
        guard address != selection else { return }
        selection = address
        trail = []
        stopFollowing()
        requestTraffic()
    }

    /// Keeps the map where the aircraft is now. A motion to another place goes on.
    private func stopFollowing() {
        guard camera.followedAircraft != nil else { return }
        camera.stopFollowing(at: now)
        viewportDidChange()
    }

    // MARK: Destinations

    /// Shows the surroundings of a place.
    func show(_ location: Coordinate, radius: NauticalMiles = 40, isAnimated: Bool) {
        focus = .chosenPlace
        show(CoverageArea(center: location, radius: radius), isAnimated: isAnimated)
    }

    /// Shows the surroundings of the user, and stays there until they move the map.
    func showUser(at location: Coordinate, isAnimated: Bool) {
        focus = .user
        show(CoverageArea(center: location, radius: 40), isAnimated: isAnimated)
    }

    /// Shows the surroundings of the user as soon as their location is known.
    func showUserWhenLocated() { if focus != .undecided { focus = .elsewhere } }

    /// Has to be called for every new location of the user.
    func userDidMove(to location: Coordinate) {
        switch focus {
        case .undecided, .elsewhere: showUser(at: location, isAnimated: false)
        case .chosenPlace: break
        case .user:
            // The next update corrects what is left out during an animation.
            guard pendingArea == nil, camera.endOfMotion(at: now) == nil else { return }
            // Nobody can see smaller steps, and the location changes every second in a car.
            guard viewport.center.distance(to: location) > 2 * viewport.milesPerPoint else { return }
            camera.move(to: viewport.centered(at: location), at: now, isAnimated: false)
            viewportDidChange()
        }
    }

    /// Shows the traffic of the whole world if the location of the user is not available. A place that the user has chosen
    /// remains.
    func showWorld() {
        guard focus == .undecided || focus == .user else { return }
        focus = .elsewhere
        pendingArea = nil
        camera.move(to: Self.world(size: viewport.size), at: now, isAnimated: false)
        viewportDidChange()
    }

    private func show(_ area: CoverageArea, isAnimated: Bool) {
        let size = viewport.size
        // Before the first layout, the size is one point.
        guard size.width > 1 else {
            pendingArea = area
            return
        }
        let viewport = MapViewport(around: area.center, radius: area.radius, size: size)
        camera.move(to: viewport, at: now, isAnimated: isAnimated)
        viewportDidChange()
    }

    /// Selects an aircraft and moves the map with it.
    public func keepCentered(_ track: Track, isAnimated: Bool) {
        select(track.address)
        moveCamera { $0.follow(track, at: now, isAnimated: isAnimated) }
        if let picture = picture.value { camera.update(with: picture, at: now) }
    }

    // MARK: Contents

    private func viewportDidChange() {
        requestTraffic()
        loadBackground()
        playback?.load(for: viewport)
        isMoving = true
        motionTask?.cancel()
        motionTask = core.environment.startMainTask { [self] in
            // During a gesture, this function is called again soon.
            let end = camera.endOfMotion(at: now) ?? now + 0.3
            guard (try? await clock.sleep(for: end - now)) != nil else { return }
            isMoving = false
        }
    }

    private func requestTraffic() {
        guard viewCount > 0, playback == nil, focus != .undecided else { return core.setMapRequest(nil) }
        core.setMapRequest(MapRequest(viewport: viewport, traffic: shownTraffic))
    }

    private var shownTraffic: TrafficSelection {
        var traffic = TrafficSelection()
        traffic.filter = searchFilter?.filter ?? filter
        traffic.pinnedAircraft = Set([selection].compactMap(\.self))
        traffic.includesGroundTraffic = includesGroundTraffic
        return traffic
    }

    /// Creates a new background if necessary. This takes some milliseconds, during which the map can move on.
    private func loadBackground() {
        guard backgroundTask == nil else { return }
        backgroundTask = core.environment.startMainTask { [self] in
            while background?.covers(viewport) != true { background = await Self.background(for: viewport) }
            backgroundTask = nil
        }
    }

    /// Does not run on the main actor.
    private nonisolated static func background(for viewport: MapViewport) async -> MapBackground {
        MapBackground(for: viewport)
    }

    // MARK: Playback

    /// - Throws: `CancellationError` if the task has been cancelled in the meantime. Loading can take about a second.
    public func play(_ period: ClosedRange<Date>) async throws {
        try await play(period, maximumPositionCount: TrafficRecorder.maximumPositionCount)
    }

    func play(_ period: ClosedRange<Date>, maximumPositionCount: Int) async throws {
        let playback = try await PlaybackModel(
            period,
            on: viewport,
            maximumPositionCount: maximumPositionCount,
            core: core
        )
        try Task.checkCancellation()
        self.playback?.close()
        playback.isPlaying = viewCount > 0
        self.playback = playback
        // The live aircraft is somewhere else.
        stopFollowing()
        // The user can have moved the map in the meantime.
        playback.load(for: viewport)
        requestTraffic()
    }

    public func stopPlayback() {
        playback?.close()
        playback = nil
        requestTraffic()
    }

    // MARK: Drawing

    /// Whether all frames look the same, because a recording is paused or has ended.
    public var isStill: Bool { !isMoving && playback?.isPlaying == false }

    /// The time between two frames, or `nil` for the frame rate of the screen.
    public var frameInterval: Seconds? {
        isMoving ? nil : max(minimumFrameInterval ?? 0, viewport.frameInterval / (playback?.speed.rawValue ?? 1))
    }

    public func snapshot(at time: Timestamp) -> MapSnapshot {
        let viewport = camera.viewport(at: time)
        let traffic: MapSnapshot.Traffic? =
            if let playback {
                .recorded(playback.recording, playback.clock.date(at: time), shownTraffic)
            } else {
                picture.value.map { .live($0, time) }
            }
        return MapSnapshot(
            viewport: viewport,
            currentBackground: background,
            baseMap: viewport.milesPerPoint < Self.maximumMilesPerPointWithBaseMap ? baseMap : nil,
            traffic: traffic,
            selection: selection,
            trail: playback == nil ? trail(at: time) : []
        )
    }

    /// The path of the selected aircraft up to its symbol.
    private func trail(at time: Timestamp) -> [Coordinate] {
        guard let picture = picture.value, let aircraft = picture.aircraft.first(where: { $0.id == selection }),
            let point = aircraft.trajectory.point(at: time)
        else { return trail.map(\.position) }
        return trail.map(\.position) + [picture.projection.coordinate(of: point.position)]
    }
}
