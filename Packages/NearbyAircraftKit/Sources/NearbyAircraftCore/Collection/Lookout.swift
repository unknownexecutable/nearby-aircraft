import Foundation

/// Looks out for aircraft that the user is waiting for while they are still far away.
actor Lookout {
    /// The aircraft that will most likely come into view within the next 25 minutes, the next one first.
    nonisolated let expectedViews = AsyncCurrentValue<[UpcomingView]>([])
    /// Measured with all aircraft that the lookout has seen in the last minutes. `nil` if there are too few.
    nonisolated let upperAir = AsyncCurrentValue<UpperAir?>(nil)

    private let feeds: FeedPool
    private let routes: RouteService
    private let collection: AircraftCollection
    private let dailyTargets: DailyTargets
    private let environment: CoreEnvironment
    /// The latest one is last.
    private var recentScans: [TrafficScan] = []

    /// Within 25 minutes, a jet flies about 200 miles.
    static let radius = 250
    private static let interval: Seconds = 240
    /// Each of them can cost a request for its route.
    private static let maximumCandidateCount = 20
    /// With a single scan, the temperature would jump by a degree or two every time.
    private static let maximumRecentScanCount = 3

    init(
        feeds: FeedPool,
        routes: RouteService,
        collection: AircraftCollection,
        dailyTargets: DailyTargets,
        environment: CoreEnvironment
    ) {
        self.feeds = feeds
        self.routes = routes
        self.collection = collection
        self.dailyTargets = dailyTargets
        self.environment = environment
    }

    /// Looks around the user every few minutes, until the task is cancelled.
    ///
    /// - Parameter dataUsage: Is asked before every query.
    func run(_ inputs: AsyncCurrentValue<CoreInputs>, dataUsage: @Sendable () -> DataUsage) async {
        let clock = environment.clock
        var last: (location: Coordinate, time: Timestamp)?
        while !Task.isCancelled {
            let revision = inputs.revision
            var timeout = Self.interval
            if let location = revision.value.ownLocation {
                let interval = Self.interval * dataUsage().intervalFactor
                if let last, last.location.isClose(to: location), clock.now - last.time < interval {
                    timeout = last.time + interval - clock.now
                } else {
                    let time = clock.now
                    let hasAnswer = await look(around: location, inputs)
                    // Without an answer, the last expectations remain until the next attempt a minute later.
                    last = (location, hasAnswer ? time : time - interval + 60)
                    continue
                }
            } else {
                last = nil
                if !expectedViews.value.isEmpty { expectedViews.send([]) }
                recentScans = []
                if upperAir.value != nil { upperAir.send(nil) }
            }
            await inputs.waitForChange(after: revision.number, timeout: timeout, clock)
        }
    }

    /// Gives up if the user has gone somewhere else, or if they do not allow the use of their location any more.
    ///
    /// - Returns: Whether a server has responded.
    private func look(around location: Coordinate, _ inputs: AsyncCurrentValue<CoreInputs>) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                let query = FeedQuery.around(CoarseCoordinate(location), radius: Self.radius)
                guard let scan = try? await self.feeds.scan(query, priority: .routine) else { return false }
                await self.measureUpperAir(with: scan, around: location)
                await self.update(from: scan, around: location)
                return true
            }
            group.addTask {
                var revision = inputs.revision
                while revision.value.ownLocation?.isClose(to: location) == true, !Task.isCancelled {
                    revision = await inputs.next(after: revision.number) ?? revision
                }
                return false
            }
            defer { group.cancelAll() }
            return await group.next() ?? false
        }
    }

    private func measureUpperAir(with scan: TrafficScan, around location: Coordinate) {
        recentScans.append(scan)
        recentScans.removeAll { old in
            old.coverage.map { !$0.center.isClose(to: location) } ?? true || scan.timestamp - old.timestamp > 1200
        }
        recentScans = recentScans.suffix(Self.maximumRecentScanCount)
        upperAir.send(UpperAir(from: recentScans.flatMap(\.reports), around: location))
    }

    /// Finds out which aircraft in a scan the user is waiting for, and which of them will come into view.
    func update(from scan: TrafficScan, around location: Coordinate) async {
        await collection.load()
        await dailyTargets.load()
        let now = environment.clock.now
        var views: [UpcomingView] = []
        let awaitedAircraft = AwaitedAircraft(collection.contents.value, dailyTargets.targets.value)
        for track in Self.candidates(among: scan.reports, for: awaitedAircraft, around: location) {
            if let view = await routes.upcomingView(of: track, from: location, at: now) { views.append(view) }
        }
        expectedViews.send(views.sorted { ($0.time, $0.id) < ($1.time, $1.id) })
    }

    /// The aircraft that can come into view. Those for the targets of the day are first, and then the rarest ones.
    static func candidates(
        among reports: [PositionReport],
        for awaitedAircraft: AwaitedAircraft,
        around location: Coordinate
    ) -> [Track] {
        let tracks = reports.map { Track($0) }.filter {
            LongRangePath.canLead($0, to: location) && awaitedAircraft.contains($0, ofTypesAtLeast: .uncommon)
        }
        return tracks.map { track in
            let dailyCount = Atlas.bundled.aircraftType(track.type)?.dailyCount ?? .infinity
            return (track: track, rank: (awaitedAircraft.reachesTarget(track) ? 0 : 1, dailyCount, track.address))
        }.sorted { $0.rank < $1.rank }.prefix(maximumCandidateCount).map(\.track)
    }
}

extension Coordinate {
    /// Whether about the same aircraft are in view.
    fileprivate func isClose(to other: Coordinate) -> Bool { distance(to: other) < 10 }
}
