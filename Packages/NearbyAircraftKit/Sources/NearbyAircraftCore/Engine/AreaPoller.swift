import Foundation

/// How complete the traffic in an area is.
public enum Coverage: Sendable {
    /// There is no data yet.
    case loading
    /// There is data for some parts.
    case partial
    case complete
    /// The servers do not respond.
    case failing
}

/// Keeps the traffic around the user and on the map up to date.
///
/// Every server has its own worker. As soon as the server accepts a request, the worker asks for the area whose data is the most
/// outdated compared to its interval. If a server is slow or down, the others go on without it.
actor AreaPoller {
    struct Request: Sendable, Equatable {
        /// `nil` if it is not known where the user is.
        var surroundings: CoverageArea?
        /// Whether the user does not allow the app to know their location.
        var isLocationDenied = false
        /// `nil` if no map is visible.
        var viewport: MapViewport?
        var dataUsage = DataUsage.unrestricted
    }

    private struct Target {
        let area: CoverageArea
        let interval: Seconds

        /// Areas without aircraft, such as oceans, are queried less often.
        var intervalIfEmpty: Seconds { min(maximumInterval, 4 * interval) }
    }

    private struct Scan {
        let area: CoverageArea
        let provider: FeedProvider
        /// When the request was sent. The list can be older, but the server would not have a newer one yet.
        let start: Timestamp
        /// How many scans of the area by this server have found nothing, in a row. A single one can be a coincidence.
        let emptyCount: Int
    }

    private struct Failures {
        /// In a row.
        private(set) var count = 0
        private(set) var retryTime = Timestamp.distantPast

        /// After this time, the connection can be another one.
        static let memory: Seconds = 1800

        /// A single failure happens often and says little.
        var areRepeated: Bool { count > 1 }

        func areRecent(at time: Timestamp) -> Bool { time < retryTime + (areRepeated ? Self.memory : 120) }

        mutating func add(at time: Timestamp) {
            count += 1
            retryTime = time + min(60, exp2(Double(count)))
        }
    }

    /// What the worker of a server is doing, and what it knows about its server.
    private struct Worker {
        /// The area that is being loaded.
        var query: (area: CoverageArea, start: Timestamp)?
        /// The user is waiting for the first one.
        var isFirstQuery = true
        /// The limits of the server allow no request before this time.
        var availableTime = Timestamp.distantPast
        /// Of all areas together. A success of any of them ends an outage.
        var failures = Failures()
        /// An area can also fail alone, for example because its response is too large for a slow connection.
        var areaFailures: [CoverageArea: Failures] = [:]
    }

    nonisolated let request = AsyncCurrentValue(Request())
    nonisolated let surroundingsCoverage = AsyncCurrentValue(Coverage.loading)
    nonisolated let mapCoverage = AsyncCurrentValue(Coverage.loading)

    private let environment: CoreEnvironment
    private let feeds: FeedPool
    private let tracks: TrackStore
    private var plan: AreaPlan?
    /// The latest scan of each area by each server.
    private var scans: [Scan] = []
    private var workers: [FeedProvider: Worker] = [:]
    /// When a worker has last stopped waiting for the map to rest.
    private var lastWaitEnd = Timestamp.distantPast

    /// An area with older data comes first, as if there was none. If only the server with a daily quota is left, it accepts a
    /// request every 196 seconds, and the aircraft of an area are removed after 480.
    private static let maximumScanAge: Seconds = 280
    /// The longest time between two scans of an area. If the servers take turns, each of them sees the area again before the
    /// aircraft that only it receives are removed.
    private static let maximumInterval: Seconds = 220
    /// After this time, a scan has no effect any more.
    private static let scanMemory = 2 * maximumInterval + 20

    init(feeds: FeedPool, tracks: TrackStore, environment: CoreEnvironment) {
        self.feeds = feeds
        self.tracks = tracks
        self.environment = environment
    }

    /// Queries the areas until the task is cancelled.
    func run() async {
        for provider in FeedProvider.allCases { workers[provider] = Worker() }
        await withDiscardingTaskGroup { group in
            group.addTask { await self.keepCoverageUpToDate() }
            for provider in FeedProvider.allCases { group.addTask { await self.runWorker(for: provider) } }
        }
    }

    private func runWorker(for provider: FeedProvider) async {
        var viewport = request.value.viewport
        var lastConnection = feeds.connections.revision.number
        while !Task.isCancelled {
            if request.value.viewport != viewport { await waitUntilMapRests() }
            let (request, connection) = (request.revision, feeds.connections.revision.number)
            viewport = request.value.viewport
            // The device was offline.
            if connection != lastConnection { workers[provider] = Worker() }
            lastConnection = connection

            let now = environment.clock.now
            let dueTimes = targets(for: request.value).map { (target: $0, time: dueTime(of: $0, for: provider)) }
            if let target = nextTarget(of: dueTimes.filter { $0.time <= now }.map(\.target), for: provider) {
                await load(target.area, from: provider)
            } else {
                let nextTime = dueTimes.map(\.time).min() ?? now + 60
                await environment.waitForChange(
                    of: self.request,
                    after: request.number,
                    or: feeds.connections,
                    after: connection,
                    timeout: min(60, nextTime - now)
                )
            }
        }
    }

    /// While the user moves the map, most of the areas on the way are not worth a query. One every 1.2 seconds is enough.
    private func waitUntilMapRests() async {
        let clock = environment.clock
        let start = clock.now
        while clock.now - max(start, lastWaitEnd) < 1.2 {
            let number = request.revision.number
            await request.waitForChange(after: number, timeout: 0.3, clock)
            if request.revision.number == number { return }
        }
        lastWaitEnd = clock.now
    }

    // MARK: Targets

    private func targets(for request: Request) -> [Target] { surroundingsTargets(request) + mapTargets(request) }

    private func surroundingsTargets(_ request: Request) -> [Target] {
        guard let area = request.surroundings else { return [] }
        let factor = request.dataUsage == .minimal ? DataUsage.minimal.intervalFactor : 1
        func target(margin: NauticalMiles, interval: Seconds) -> Target {
            let radius = min(AreaPlan.maximumRadius, area.radius + margin)
            let circle = CoverageArea(center: area.center, radius: radius)
            return Target(area: circle, interval: interval * factor)
        }
        // The predictions need to know the aircraft that will enter the area in the next minutes.
        return [target(margin: 50, interval: 60), target(margin: 10, interval: 5)]
    }

    private func mapTargets(_ request: Request) -> [Target] {
        guard let viewport = request.viewport else {
            plan = nil
            return []
        }
        let maximumCount = request.dataUsage.maximumAreaCount
        let plan: AreaPlan
        if let current = self.plan, current.viewport == viewport, current.maximumCount == maximumCount {
            plan = current
        } else {
            plan = AreaPlan(for: viewport, maximumCount: maximumCount, previous: self.plan)
            self.plan = plan
        }
        let interval = Self.interval(milesPerPoint: viewport.milesPerPoint, isSingleArea: plan.isSingleArea)
        return plan.areas.map { Target(area: $0, interval: interval * request.dataUsage.intervalFactor) }
    }

    /// Returns the time between two queries of an area on the map.
    ///
    /// An aircraft that starts to turn right after a scan soon deviates from its predicted position by about a tenth of the
    /// distance it has flown. The interval limits this error to 3 points on the screen.
    static func interval(milesPerPoint: Double, isSingleArea: Bool) -> Seconds {
        let maximumError = 3 * milesPerPoint
        let typicalSpeed: Knots = 480
        let interval = maximumError / (0.1 * typicalSpeed / 3600)
        // Several areas have to share the capacity of the servers.
        return interval.clamped(to: isSingleArea ? 5...15 : 20...60)
    }

    // MARK: Schedule

    /// Returns the latest scan that includes a target, or `nil` if there is none that is of any use.
    ///
    /// - Parameter provider: The server that would be asked next, or `nil` if every scan counts. An empty list can come from a
    ///   server that has lost its receivers, so the one of another server only counts if this one has found nothing either, twice
    ///   in a row.
    private func lastScan(of target: Target, for provider: FeedProvider? = nil) -> Scan? {
        let now = environment.clock.now
        let ownScan = provider.flatMap { scan(of: target.area, by: $0) }
        // If the servers take turns, a server scans an area in every other interval.
        let hasFoundNothing =
            ownScan.map { $0.emptyCount > 1 && now - $0.start < 2 * target.intervalIfEmpty + 20 } ?? false
        return scans.filter { scan in
            let isReliable = scan.emptyCount == 0 || scan.provider == provider || hasFoundNothing
            return scan.area.contains(target.area) && now - scan.start < Self.maximumScanAge
                && (provider == nil || isReliable)
        }.max { $0.start < $1.start }
    }

    private func scan(of area: CoverageArea, by provider: FeedProvider) -> Scan? {
        scans.first { $0.area == area && $0.provider == provider }
    }

    private func addScan(of area: CoverageArea, by provider: FeedProvider, start: Timestamp, isEmpty: Bool) {
        let emptyCount = isEmpty ? (scan(of: area, by: provider)?.emptyCount ?? 0) + 1 : 0
        scans.removeAll { old in
            old.area == area && old.provider == provider || start - old.start > Self.scanMemory
        }
        scans.append(Scan(area: area, provider: provider, start: start, emptyCount: emptyCount))
    }

    private func interval(of target: Target, after scan: Scan) -> Seconds {
        scan.emptyCount > 1 ? target.intervalIfEmpty : min(Self.maximumInterval, target.interval)
    }

    private func dueTime(of target: Target, for provider: FeedProvider) -> Timestamp {
        let worker = workers[provider] ?? Worker()
        let areaRetryTime = worker.areaFailures[target.area]?.retryTime ?? .distantPast
        var time = max(worker.availableTime, worker.failures.retryTime, areaRetryTime)
        if let scan = lastScan(of: target, for: provider) {
            // The servers have different receivers, so they take turns.
            let delay = scan.provider == provider ? 0.2 : 0
            time = max(time, scan.start + interval(of: target, after: scan) + delay)
        }
        // A server that has just failed is not worth waiting for.
        for other in workers.filter({ $0.key != provider && $0.value.failures.count == 0 }).values {
            guard let query = other.query, query.area.contains(target.area) else { continue }
            time = max(time, query.start + FeedPool.headStart)
        }
        return time
    }

    /// Returns the most urgent target, or a larger area around it that is due as well. One request is then enough for both.
    private func nextTarget(of due: [Target], for provider: FeedProvider) -> Target? {
        let worker = workers[provider] ?? Worker()
        let mostUrgent = due.max { urgency(of: $0, for: provider) < urgency(of: $1, for: provider) }
        guard let mostUrgent else { return nil }
        return due.filter { $0.area.contains(mostUrgent.area) && worker.areaFailures[$0.area] == nil }
            .max { $0.area.radius < $1.area.radius } ?? mostUrgent
    }

    /// The higher, the sooner. Usually it is the age of the data in intervals that counts. After a failure, it is the area that
    /// has failed the least. Otherwise, one that always fails would block all others.
    private func urgency(of target: Target, for provider: FeedProvider) -> (Int, Double, Int) {
        let now = environment.clock.now
        let worker = workers[provider] ?? Worker()
        let failures = worker.areaFailures[target.area] ?? Failures()
        let scan = lastScan(of: target, for: provider)
        let age = scan.map { (now - $0.start) / interval(of: target, after: $0) }
        // Among areas without data, only recent failures count. The surroundings or the center of the map would otherwise be
        // left out for a long time after a single one.
        return (
            worker.failures.count > 0 ? -failures.count : 0,
            age ?? .infinity,
            failures.areRecent(at: now) ? -failures.count : 0
        )
    }

    // MARK: Coverage

    /// The coverage also changes when the user moves the map, or when data becomes too old.
    private func keepCoverageUpToDate() async {
        while !Task.isCancelled {
            let number = request.revision.number
            updateCoverage()
            await request.waitForChange(after: number, timeout: 10, environment.clock)
            // During a gesture, there is a change for every frame. The only possible error is the cancellation.
            try? await environment.clock.sleep(for: 0.3)
        }
    }

    private func updateCoverage() {
        surroundingsCoverage.sendIfChanged(coverage(of: surroundingsTargets(request.value)))
        mapCoverage.sendIfChanged(coverage(of: mapTargets(request.value)))
    }

    private func coverage(of targets: [Target]) -> Coverage {
        guard !targets.isEmpty else { return .loading }
        if targets.allSatisfy(isFailing) { return .failing }
        let scannedCount = targets.count { lastScan(of: $0) != nil }
        return scannedCount == 0 ? .loading : scannedCount < targets.count ? .partial : .complete
    }

    /// Whether no server can load a target at the moment. For a minute, the predictions hide that.
    private func isFailing(_ target: Target) -> Bool {
        let now = environment.clock.now
        if let scan = lastScan(of: target), now - scan.start < 60 { return false }
        return workers.values.allSatisfy { worker in
            // A server that works and only waits for its quota sends new data before the old is of no use any more.
            let tolerance = worker.failures.count == 0 ? Self.maximumScanAge : 0
            return worker.availableTime > now + tolerance || worker.failures.areRepeated
                || worker.areaFailures[target.area]?.areRepeated == true
        }
    }

    // MARK: Queries

    private func load(_ area: CoverageArea, from provider: FeedProvider) async {
        let isLocationDenied = request.value.isLocationDenied
        var worker = workers[provider] ?? Worker()
        let start = environment.clock.now
        workers[provider]?.query = (area, start)
        do {
            let priority = worker.isFirstQuery ? RequestPriority.immediate : .persistent
            worker.isFirstQuery = false
            let scan = try await download(area, from: provider, priority: priority)
            (worker.failures, worker.areaFailures[area]) = (Failures(), nil)
            // Nothing may reveal the location after the user has withdrawn the permission, not even the traffic.
            if request.value.isLocationDenied == isLocationDenied {
                await tracks.ingest(scan)
                addScan(of: area, by: provider, start: start, isEmpty: scan.reports.isEmpty)
            }
            workers[provider] = worker
        } catch {
            let now = environment.clock.now
            if case FeedError.limited(let delay) = error {
                worker.availableTime = now + delay
            } else if !(error is CancellationError) {
                worker.failures.add(at: now)
                worker.areaFailures[area, default: Failures()].add(at: now)
                worker.areaFailures = worker.areaFailures.filter { $0.value.retryTime > now - Failures.memory }
            }
            workers[provider] = worker
            // Another worker may be waiting for the area. Every update wakes it up.
            request.update { _ in }
        }
        updateCoverage()
    }

    /// Gives up if the map shows another place before the response has arrived over a slow connection.
    private func download(
        _ area: CoverageArea,
        from provider: FeedProvider,
        priority: RequestPriority
    ) async throws -> TrafficScan {
        let query = FeedQuery.around(CoarseCoordinate(area.center), radius: Int(area.radius.rounded(.up)))
        return try await withThrowingTaskGroup(of: TrafficScan.self) { group in
            group.addTask { [feeds] in try await feeds.scan(query, from: provider, priority: priority) }
            group.addTask {
                repeat {
                    try await self.environment.clock.sleep(for: FeedPool.headStart)
                } while await self.isNeeded(area)
                throw CancellationError()
            }
            defer { group.cancelAll() }
            guard let scan = try await group.next() else { throw CancellationError() }
            return scan
        }
    }

    private func isNeeded(_ area: CoverageArea) -> Bool {
        targets(for: request.value).contains { area.contains($0.area) }
    }
}
