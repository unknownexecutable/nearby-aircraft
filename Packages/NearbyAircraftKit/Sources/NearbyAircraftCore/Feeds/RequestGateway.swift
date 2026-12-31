import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends all requests of the engine and keeps to the limits of the servers.
actor RequestGateway {
    /// Changes whenever the device is online again. Whoever waits before another attempt should then try at once.
    nonisolated let connections = AsyncCurrentValue(0)

    private let transport: any HTTPTransport
    private let environment: CoreEnvironment
    private let cache: Database
    /// The latest records. They are used while the database is not available, such as before the first unlock.
    private var records: [String: ServerRecord] = [:]

    /// - Parameter cache: Stores the responses and the records of the servers. All processes of the app have to use the same.
    init(transport: any HTTPTransport, environment: CoreEnvironment, cache: Database) {
        self.transport = transport
        self.environment = environment
        self.cache = cache
    }

    /// Has to be called when the device is online again. The servers were not to blame for the failures before.
    func deviceDidConnect() async {
        for server in records.keys { await update(server) { record, _ in record.forgetFailures() } }
        connections.update { $0 += 1 }
    }

    /// - Throws: ``FeedError``, or `CancellationError` if the task was cancelled.
    nonisolated func fetch<Value: Sendable>(
        _ url: URL,
        from policy: RequestPolicy,
        priority: RequestPriority,
        decode: @Sendable (Data, HTTPURLResponse) throws -> Value
    ) async throws -> Value {
        // A request is counted before it is sent, in case the process ends in between.
        while let delay = await update(policy.server, { $0.reserveRequest(policy, priority, at: $1) }) {
            // Something else has used the same server a moment ago. Waiting is better than an error.
            guard delay <= policy.minimumInterval else { throw FeedError.limited(delay) }
            try await environment.clock.sleep(for: delay)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = policy.timeout
        let start = environment.clock.now
        let body: Data
        let response: HTTPURLResponse
        do {
            (body, response) = try await environment.withTimeout(policy.maximumDuration) { [transport, request] in
                try await transport.data(for: request)
            }
        } catch {
            // A server that has not responded for a while is the likely reason for a cancellation. Another one was faster. Persistent
            // requests are cancelled for other reasons.
            let wasTooSlow = priority != .persistent && environment.clock.now - start >= policy.timeout / 2
            if !Task.isCancelled || wasTooSlow {
                await update(policy.server) { $0.recordFailure(longestPause: 60, at: $1) }
            }
            try Task.checkCancellation()
            throw FeedError.noResponse
        }

        let remainingRequests = response.number(inHeader: "X-RateLimit-Remaining").map { Int($0) }
        switch response.statusCode {
        case 200:
            do {
                let value = try decode(body, response)
                await update(policy.server) { record, _ in
                    record.recordSuccess(remainingRequests: remainingRequests, policy)
                }
                return value
            } catch {
                environment.logError("\(policy.server) sent an invalid response: \(error)")
                await update(policy.server) { $0.recordFailure(longestPause: 900, at: $1) }
                throw FeedError.invalidResponse
            }
        // The weather service responds with 204 if it has no report.
        case 204, 404:
            await update(policy.server) { record, _ in
                record.recordSuccess(remainingRequests: remainingRequests, policy)
            }
            throw FeedError.notFound
        default:
            let isRejected = [401, 403, 429].contains(response.statusCode)
            let retry =
                response.number(inHeader: "Retry-After")
                ?? (isRejected ? response.number(inHeader: "X-RateLimit-Reset") : nil)
            await update(policy.server) { record, now in
                guard isRejected || retry != nil else { return record.recordFailure(longestPause: 900, at: now) }
                // Some servers send a point in time instead of a duration.
                let delay = retry.map { $0 < 1e9 ? $0 : max(0, $0 - now.timeIntervalSince1970) }
                record.recordRejection(retryAfter: delay, remainingRequests: remainingRequests, policy, at: now)
            }
            throw FeedError.status(response.statusCode)
        }
    }

    /// Returns a stored response if it is new enough, and sends a request otherwise.
    ///
    /// - Parameters:
    ///   - maximumAge: The age up to which no request is needed.
    ///   - staleIfError: The age up to which a stored response is better than none, if the request fails.
    nonisolated func fetch<Value: Sendable>(
        _ url: URL,
        from policy: RequestPolicy,
        priority: RequestPriority,
        maximumAge: Seconds,
        staleIfError: Seconds,
        decode: @Sendable (Data) throws -> Value
    ) async throws -> Value {
        let now = environment.clock.date
        // Without the database, everything has to be loaded again.
        let cached = try? await cache.read { connection in
            (response: try connection.storedResponse(for: url), deletionCount: try connection.responseDeletionCount)
        }
        let stored = cached?.response
        let age = stored.map { abs(now.timeIntervalSince($0.date)) } ?? .infinity
        let storedValue = stored.flatMap { try? decode($0.body) }
        if let storedValue, age < maximumAge { return storedValue }
        do {
            let (value, body) = try await fetch(url, from: policy, priority: priority) { body, _ in
                (try decode(body), body)
            }
            if let cached {
                try? await cache.write { connection in
                    try connection.storeResponse(body, for: url, at: now, deletionCount: cached.deletionCount)
                }
            }
            return value
        } catch let error as FeedError {
            if let storedValue, age < staleIfError { return storedValue }
            throw error
        }
    }

    /// Changes the record of a server in a single step that no other process can interrupt.
    @discardableResult
    private func update<Result: Sendable>(
        _ server: String,
        _ change: @escaping @Sendable (inout ServerRecord, _ now: Date) -> Result
    ) async -> Result {
        let clock = environment.clock
        let known = records[server] ?? ServerRecord()
        do {
            let (result, record) = try await cache.write { connection in
                let now = clock.date
                let stored = try connection.value(ServerRecord.self, for: "server." + server)
                // The last changes are not in the database if the device was full.
                var record = stored?.merging(known, at: now) ?? known
                let result = change(&record, now)
                try connection.setValue(record, for: "server." + server)
                return (result, record)
            }
            records[server] = record
            return result
        } catch {
            var record = records[server] ?? known
            defer { records[server] = record }
            return change(&record, clock.date)
        }
    }
}

extension HTTPURLResponse {
    /// The number at the beginning of a header. `Retry-After` can also contain a date as text, which no server here sends.
    fileprivate func number(inHeader name: String) -> Double? {
        value(forHTTPHeaderField: name).flatMap { Double($0.prefix { $0.isASCII && $0.isNumber }) }
    }
}
