import Foundation

/// The requests that have been sent to a server, and how it responded.
///
/// The app and its widget extension share the records in a database, because servers count their requests together.
struct ServerRecord: Sendable, Codable {
    private(set) var lastRequest = Date.distantPast
    /// The start of the day in UTC that ``requestCount`` belongs to.
    private(set) var day = Date.distantPast
    private(set) var requestCount = 0
    private(set) var pause: DateInterval?
    /// Whether the server has asked for the pause. Otherwise a request of the user may interrupt it.
    private(set) var isPauseMandatory = false
    private(set) var failureCount = 0

    /// Other clients of the same network address use the quota as well, and the day of the server can begin a little later.
    private static let quotaReserve = 10

    /// Adds what only another record of the same server contains, because it could not be stored.
    func merging(_ other: ServerRecord, at now: Date) -> ServerRecord {
        /// If the user has set the clock back, a time in the future is an old one.
        func requestDate(of record: ServerRecord) -> Date {
            record.lastRequest > now ? .distantPast : record.lastRequest
        }
        var (latest, older) = requestDate(of: other) > requestDate(of: self) ? (other, self) : (self, other)
        if latest.day == older.day { latest.requestCount = max(latest.requestCount, older.requestCount) }
        // Of the pauses that the server has asked for, the one that ends last counts.
        let pauses = [latest, older].filter(\.isPauseMandatory).compactMap(\.pause).filter { $0.contains(now) }
        if let pause = pauses.max(by: { $0.end < $1.end }) {
            (latest.pause, latest.isPauseMandatory) = (pause, true)
        }
        return latest
    }

    /// Counts a request if it may be sent now. Returns how long it has to wait otherwise.
    mutating func reserveRequest(_ policy: RequestPolicy, _ priority: RequestPriority, at now: Date) -> Seconds? {
        // The user has set the clock back.
        if lastRequest > now { lastRequest = .distantPast }
        let interval = now.timeIntervalSince(lastRequest)
        if interval < policy.minimumInterval { return policy.minimumInterval - interval }

        // If the user sets the clock back, the pause begins in the future and has no effect.
        if let pause, pause.contains(now), isPauseMandatory || priority == .routine {
            return pause.end.timeIntervalSince(now)
        }

        let today = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400)
        if day != today {
            day = today
            requestCount = 0
        }
        if let quota = policy.dailyQuota {
            let timeOfDay = now.timeIntervalSince(today)
            let usedShare = Double(requestCount) / Double(quota - Self.quotaReserve)
            guard usedShare < 1 else { return 86_400 - timeOfDay }
            // The share that may be used grows with the day. Early on, a few requests in quick succession do no harm.
            let delay = (usedShare - 0.1) / 0.9 * 86_400 - timeOfDay
            if priority != .immediate, delay >= 0 { return max(1, delay) }
        }
        lastRequest = now
        requestCount += 1
        return nil
    }

    /// - Parameter remainingRequests: What is left of the quota according to the server.
    mutating func recordSuccess(remainingRequests: Int?, _ policy: RequestPolicy) {
        forgetFailures()
        correctCount(remainingRequests, policy)
    }

    /// Ends a pause, unless the server has asked for it. The last success can belong to an earlier request.
    mutating func forgetFailures() {
        failureCount = 0
        if !isPauseMandatory { pause = nil }
    }

    /// - Parameter delay: How long the server wants to be left alone, if it has said so.
    mutating func recordRejection(
        retryAfter delay: Seconds?,
        remainingRequests: Int?,
        _ policy: RequestPolicy,
        at now: Date
    ) {
        failureCount += 1
        // A server without a quota has no reason for a pause of more than an hour.
        let longestPause: Seconds = policy.dailyQuota == nil ? 3600 : 86_400
        startPause(of: min(delay ?? backoff(upTo: 900), longestPause), isMandatory: true, at: now)
        correctCount(remainingRequests, policy)
    }

    /// - Parameter longestPause: A server that does not respond may just be out of reach, which can change at any time.
    mutating func recordFailure(longestPause: Seconds, at now: Date) {
        failureCount += 1
        // A single failure happens often and says little.
        if failureCount > 1 { startPause(of: backoff(upTo: longestPause), isMandatory: false, at: now) }
    }

    private func backoff(upTo longestPause: Seconds) -> Seconds {
        min(longestPause, 15 * exp2(Double(min(failureCount, 10))))
    }

    private mutating func startPause(of duration: Seconds, isMandatory: Bool, at now: Date) {
        // Only the server can change a pause that it has asked for, and an earlier response cannot shorten it.
        if isPauseMandatory, let pause, pause.contains(now), !isMandatory || pause.end > now + duration { return }
        pause = DateInterval(start: now, duration: duration)
        isPauseMandatory = isMandatory
    }

    private mutating func correctCount(_ remainingRequests: Int?, _ policy: RequestPolicy) {
        guard let quota = policy.dailyQuota, let remainingRequests else { return }
        requestCount = max(requestCount, quota - remainingRequests)
    }
}
