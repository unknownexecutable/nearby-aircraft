/// The limits of a server.
struct RequestPolicy: Sendable {
    /// The app and its widget extension count the requests to a server together, under this name.
    let server: String
    let minimumInterval: Seconds
    /// The number of requests per day in UTC, or `nil` if there is no such limit.
    let dailyQuota: Int?
    /// How long the server may send nothing.
    let timeout: Seconds
    /// How long a response may take altogether. On a slow connection, the download of a long list needs many seconds.
    var maximumDuration: Seconds { timeout + 15 }

    init(server: String, minimumInterval: Seconds = 1, dailyQuota: Int? = nil, timeout: Seconds = 8) {
        self.server = server
        self.minimumInterval = minimumInterval
        self.dailyQuota = dailyQuota
        self.timeout = timeout
    }
}

enum RequestPriority: Sendable {
    /// The user is waiting for the answer.
    case immediate
    /// One of many. Such requests are spread over the day and pause when a server has problems.
    case routine
    /// Like ``routine``, but without the pause. Whoever uses it has to ask less and less often after failures.
    case persistent
}

package enum FeedError: Error, Sendable, Hashable {
    /// The request was not sent, because the limits of the server do not allow it before the given time has passed.
    case limited(Seconds)
    case noResponse
    case status(Int)
    case notFound
    case invalidResponse
    /// No provider can answer this kind of query.
    case unsupportedQuery
}
