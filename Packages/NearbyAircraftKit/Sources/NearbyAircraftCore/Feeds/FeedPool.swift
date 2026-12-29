import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Loads the positions of aircraft from several community feeds as if they were one.
///
/// Volunteers run these feeds, and any of them can be slow or offline at any time.
actor FeedPool {
    private let gateway: RequestGateway
    private let environment: CoreEnvironment
    /// The provider that was asked last. The feeds have different receivers, so taking turns finds more aircraft.
    private var lastProvider: FeedProvider?

    /// How long one provider may take before the next one is asked as well.
    static let headStart: Seconds = 2.5
    /// A list that is older than this is not a current one, but a copy that some cache has kept.
    private static let maximumListAge: Seconds = 90

    init(_ gateway: RequestGateway, environment: CoreEnvironment) {
        self.gateway = gateway
        self.environment = environment
    }

    /// See ``RequestGateway/connections``.
    nonisolated var connections: AsyncCurrentValue<Int> { gateway.connections }

    /// Asks one provider, and the next one as well if the first fails or takes too long. The first response counts.
    ///
    /// An empty list can come from a server that has lost its receivers. If the user is waiting for the answer, it only counts if
    /// the others have found nothing either.
    ///
    /// - Throws: ``FeedError`` if all providers fail, or `CancellationError` if the task was cancelled.
    func scan(_ query: FeedQuery, priority: RequestPriority) async throws -> TrafficScan {
        var providers = FeedProvider.allCases.filter { $0.parts(of: query) == [query] }
        if let index = providers.firstIndex(where: { $0 == lastProvider }) {
            providers.append(providers.remove(at: index))
        }

        func isConclusive(_ scan: TrafficScan) -> Bool { !scan.reports.isEmpty || priority != .immediate }
        // The number of providers that have not been of any help.
        let failureCount = AsyncCurrentValue(0)
        return try await withThrowingTaskGroup(of: TrafficScan.self) { group in
            for (index, provider) in providers.enumerated() {
                group.addTask {
                    if index > 0 {
                        await failureCount.waitForChange(
                            after: index - 1,
                            timeout: Double(index) * Self.headStart,
                            self.environment.clock
                        )
                        try Task.checkCancellation()
                    }
                    do {
                        let scan = try await self.scan(query, from: provider, priority: priority)
                        if !isConclusive(scan) { failureCount.update { $0 += 1 } }
                        return scan
                    } catch {
                        failureCount.update { $0 += 1 }
                        throw error
                    }
                }
            }
            var emptyScan: TrafficScan?
            var firstError: (any Error)?
            while let result = await group.nextResult() {
                switch result {
                case .success(let scan) where isConclusive(scan):
                    group.cancelAll()
                    return scan
                case .success(let scan): emptyScan = scan
                case .failure(let error): firstError = firstError ?? error
                }
            }
            try Task.checkCancellation()
            if let emptyScan { return emptyScan }
            throw firstError ?? FeedError.unsupportedQuery
        }
    }

    /// Asks one provider after the other until one knows any of the aircraft.
    ///
    /// The receivers of the feeds are in different places, so an aircraft that one does not know is often known to another.
    func find(_ query: FeedQuery, priority: RequestPriority) async throws -> TrafficScan {
        // The fewer requests, the better. Between equals, the one without a daily quota is first.
        let candidates = FeedProvider.allCases.map { (provider: $0, parts: $0.parts(of: query)) }
            .filter { !$0.parts.isEmpty }.sorted { first, second in
                (first.parts.count, first.provider.policy.dailyQuota ?? 0)
                    < (second.parts.count, second.provider.policy.dailyQuota ?? 0)
            }
        var emptyScan: TrafficScan?
        var firstError: (any Error)?
        for (provider, parts) in candidates {
            var result: TrafficScan?
            do {
                for part in parts {
                    var scan = try await scan(part, from: provider, priority: priority)
                    scan.reports = (result?.reports ?? []) + scan.reports
                    result = scan
                }
                emptyScan = result
            } catch {
                try Task.checkCancellation()
                firstError = firstError ?? error
            }
            // Even if one of several requests has failed, the user should see what the others have found.
            if let result, !result.reports.isEmpty { return result }
        }
        if let emptyScan { return emptyScan }
        throw firstError ?? FeedError.unsupportedQuery
    }

    /// Asks a single provider.
    ///
    /// - Throws: ``FeedError``, or `CancellationError` if the task was cancelled.
    func scan(
        _ query: FeedQuery,
        from provider: FeedProvider,
        priority: RequestPriority
    ) async throws -> TrafficScan {
        guard let url = provider.url(for: query) else { throw FeedError.unsupportedQuery }
        lastProvider = provider
        let clock = environment.clock
        let sent = clock.now
        return try await gateway.fetch(url, from: provider.policy, priority: priority) { body, response in
            let received = clock.now
            let list = try JSONDecoder().decode(ReadsbList<ReadsbAircraft>.self, from: body)
            // An aircraft without a position is fine. If no entry has an address, this is not a list of aircraft.
            guard list.aircraft.isEmpty || list.aircraft.contains(where: { $0.address != nil }) else {
                throw FeedError.invalidResponse
            }
            var age = list.now.map { clock.date(of: received).timeIntervalSince($0) } ?? 0
            // The `Date` header tells the age only to the second, but that shows whether the clock of the device is right.
            if let now = list.now, let date = response.serverDate {
                let ageWhenSent = date.timeIntervalSince(now)
                let possibleAges = (ageWhenSent - 1)...(ageWhenSent + 1 + (received - sent))
                if !possibleAges.contains(age) { age = ageWhenSent }
            }
            guard abs(age) < Self.maximumListAge else { throw FeedError.invalidResponse }

            let time = received - max(0, age)
            var scan = TrafficScan(
                provider: provider,
                coverage: query.coverage,
                timestamp: time,
                reports: list.reports(at: time, around: query.coverage)
            )
            if case .address = query {
                scan.instruments = try JSONDecoder().decode(ReadsbList<ReadsbInstruments>.self, from: body).aircraft
                    .first?.readings
            }
            return scan
        }
    }
}

extension HTTPURLResponse {
    fileprivate var serverDate: Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return value(forHTTPHeaderField: "Date").flatMap { formatter.date(from: $0) }
    }
}
