import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Responds as a test wants, and remembers the requests.
private final class ScriptedTransport: HTTPTransport {
    struct Response: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = "ok"
        var delay: Seconds = 0.1
        var isLost = false
    }

    let response = Locked(Response())
    let requestDates = Locked<[Date]>([])
    private let clock: SimulatedClock

    init(_ clock: SimulatedClock) { self.clock = clock }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requestDates.withLock { $0.append(clock.trueDate) }
        let response = response.value
        try await clock.sleep(for: response.delay)
        guard !response.isLost, let url = request.url,
            let httpResponse = HTTPURLResponse(
                url: url,
                statusCode: response.status,
                httpVersion: nil,
                headerFields: response.headers
            )
        else { throw URLError(.networkConnectionLost) }
        return (Data(response.body.utf8), httpResponse)
    }
}

@Suite("Request gateway")
struct RequestGatewayTests {
    private let simulation = Simulation()
    private let transport: ScriptedTransport
    private let folder: TemporaryFolder
    private let gateway: RequestGateway
    private let url: URL

    private static let policy = RequestPolicy(server: "example.com", minimumInterval: 1, timeout: 5)

    init() throws {
        transport = ScriptedTransport(simulation.clock)
        folder = try TemporaryFolder()
        gateway = RequestGateway(transport, in: folder, simulation.environment)
        url = try #require(URL(string: "https://example.com/list"))
    }

    private func fetch(
        _ policy: RequestPolicy = policy,
        _ priority: RequestPriority = .immediate,
        with gateway: RequestGateway? = nil
    ) throws -> String {
        let gateway = gateway ?? self.gateway
        return try simulation.run { [url] in
            try await gateway.fetch(url, from: policy, priority: priority) { body, _ in
                guard body != Data("invalid".utf8) else { throw URLError(.cannotParseResponse) }
                return String(decoding: body, as: UTF8.self)
            }
        }
    }

    private func fetchCached(maximumAge: Seconds, staleIfError: Seconds = 0) throws -> String {
        try simulation.run { [gateway, url] in
            try await gateway.fetch(
                url,
                from: Self.policy,
                priority: .immediate,
                maximumAge: maximumAge,
                staleIfError: staleIfError
            ) { String(decoding: $0, as: UTF8.self) }
        }
    }

    // MARK: Limits

    @Test("waits until the minimum interval has passed")
    func waitsForInterval() throws {
        for _ in 0..<3 { #expect(try fetch() == "ok") }
        let dates = transport.requestDates.value
        #expect(zip(dates, dates.dropFirst()).allSatisfy { $1.timeIntervalSince($0) >= 1 })
        #expect(dates[2].timeIntervalSince(dates[0]) < 2.5)
    }

    @Test("counts the requests of all processes together, also after a restart")
    func sharesRecords() throws {
        let policy = RequestPolicy(server: "example.com", minimumInterval: 1, dailyQuota: 20)
        for index in 0..<10 {
            let process = RequestGateway(transport, in: folder, simulation.environment)
            #expect(try fetch(policy, with: index.isMultiple(of: 2) ? gateway : process) == "ok")
        }
        #expect(throws: FeedError.self) { try fetch(policy) }
        #expect(transport.requestDates.value.count == 10, "Ten requests are kept in reserve.")
    }

    @Test("keeps to the limits if the database is not available")
    func survivesMissingDatabase() throws {
        let gateway = RequestGateway(transport, in: folder, file: "missing/cache.sqlite", simulation.environment)
        let policy = RequestPolicy(server: "example.com", minimumInterval: 1, dailyQuota: 13)
        for _ in 0..<3 { #expect(try fetch(policy, with: gateway) == "ok") }
        #expect(throws: FeedError.self) { try fetch(policy, with: gateway) }
        #expect(transport.requestDates.value.count == 3)
    }

    @Test("sends no two requests at once, even if the user sets the clock back while the database is not available")
    func survivesClockChange() throws {
        let gateway = RequestGateway(transport, in: folder, file: "records/cache.sqlite", simulation.environment)
        let records = folder.url.appending(path: "records")
        // Without the folder, there is no database.
        #expect(try fetch(with: gateway) == "ok")
        try FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
        try simulation.advance(by: 10)
        simulation.clock.error = -86_400
        try simulation.run { [url] in
            async let first = gateway.fetch(url, from: Self.policy, priority: .immediate) { body, _ in body }
            async let second = gateway.fetch(url, from: Self.policy, priority: .immediate) { body, _ in body }
            _ = try await (first, second)
        }
        let dates = transport.requestDates.value
        #expect(dates.count == 3)
        #expect(dates[2].timeIntervalSince(dates[1]) >= 1)
    }

    @Test("still knows what has happened when the database is available again")
    func mergesRecords() throws {
        let gateway = RequestGateway(transport, in: folder, file: "records/cache.sqlite", simulation.environment)
        let records = folder.url.appending(path: "records")
        try FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
        let policy = RequestPolicy(server: "example.com", minimumInterval: 1, dailyQuota: 13)
        #expect(try fetch(policy, with: gateway) == "ok")
        let unavailableRecords = folder.url.appending(path: "unavailable")
        try FileManager.default.moveItem(at: records, to: unavailableRecords)
        for _ in 0..<2 { #expect(try fetch(policy, with: gateway) == "ok") }
        try FileManager.default.moveItem(at: unavailableRecords, to: records)
        #expect(throws: FeedError.self) { try fetch(policy, with: gateway) }
        #expect(transport.requestDates.value.count == 3)
    }

    @Test(
        "does what the server asks for in its headers",
        arguments: [(429, "Retry-After"), (429, "X-RateLimit-Reset"), (503, "Retry-After")]
    )
    func respectsHeaders(status: Int, header: String) throws {
        let end = Int(simulation.clock.date.timeIntervalSince1970) + 121
        transport.response.withLock {
            $0.status = status
            $0.headers = [header: header == "Retry-After" ? "120" : String(end)]
        }
        #expect(throws: FeedError.status(status)) { try fetch() }
        transport.response.withLock { $0 = .init() }
        #expect(throws: FeedError.self) { try fetch() }
        try simulation.advance(by: 121)
        #expect(try fetch() == "ok")
    }

    // MARK: Errors

    @Test("reports why there is no result")
    func reportsErrors() throws {
        func error(_ response: ScriptedTransport.Response) throws -> FeedError? {
            transport.response.withLock { $0 = response }
            return #expect(throws: FeedError.self) { try fetch() }
        }
        #expect(try error(.init(status: 404)) == .notFound)
        #expect(try error(.init(status: 503)) == .status(503))
        #expect(try error(.init(body: "invalid")) == .invalidResponse)
        #expect(try error(.init(isLost: true)) == .noResponse)
        #expect(try error(.init(delay: 60)) == .noResponse)
    }

    @Test(
        "does not blame the server if the caller gives up early, or does not need the response any more",
        arguments: [(.routine, 2), (.persistent, 7)] as [(RequestPriority, Seconds)]
    )
    func respectsCancellation(priority: RequestPriority, patience: Seconds) throws {
        transport.response.withLock { $0.delay = patience + 2 }
        let environment = simulation.environment
        try simulation.run { [gateway, url] in
            for _ in 0..<5 {
                let task = environment.startTask {
                    await #expect(throws: CancellationError.self) {
                        try await gateway.fetch(url, from: Self.policy, priority: priority) { _, _ in true }
                    }
                }
                try await environment.clock.sleep(for: patience)
                task.cancel()
                await task.value
            }
        }
        transport.response.withLock { $0.delay = 0 }
        #expect(try fetch(Self.policy, .routine) == "ok")
    }

    // MARK: Stored responses

    @Test("uses a stored response until it is too old")
    func usesStoredResponse() throws {
        #expect(try fetchCached(maximumAge: 60) == "ok")
        transport.response.withLock { $0.body = "new" }
        #expect(try fetchCached(maximumAge: 60) == "ok")
        #expect(transport.requestDates.value.count == 1)
        try simulation.advance(by: 61)
        #expect(try fetchCached(maximumAge: 60) == "new")
    }

    @Test("does not store the response to a request that was sent before all responses were deleted")
    func respectsDeletion() throws {
        transport.response.withLock { $0.delay = 2 }
        let cache = Database(
            path: folder.path("cache.sqlite"),
            schema: [SQLiteConnection.gatewayTables],
            executor: simulation.environment.executor
        )
        try simulation.run { [gateway, url, simulation] in
            async let response = gateway.fetch(
                url,
                from: Self.policy,
                priority: .immediate,
                maximumAge: 60,
                staleIfError: 60
            ) { String(decoding: $0, as: UTF8.self) }
            try await simulation.environment.clock.sleep(for: 1)
            try await cache.write { try $0.deleteResponses() }
            #expect(try await response == "ok")
            #expect(try await cache.read { try $0.storedResponse(for: url) } == nil)
        }
        #expect(try fetchCached(maximumAge: 60) == "ok")
        #expect(try fetchCached(maximumAge: 60) == "ok")
        #expect(transport.requestDates.value.count == 2)
    }

    @Test("does not hold the time without a connection against a server")
    func forgetsFailures() throws {
        transport.response.withLock { $0.isLost = true }
        for _ in 0..<5 {
            #expect(throws: FeedError.noResponse) { try fetch(Self.policy, .immediate) }
            try simulation.advance(by: 2)
        }
        transport.response.withLock { $0 = .init() }
        #expect(throws: FeedError.self) { try fetch(Self.policy, .routine) }
        try simulation.run { [gateway] in await gateway.deviceDidConnect() }
        #expect(try fetch(Self.policy, .routine) == "ok")
    }

    @Test("prefers an old response to none if the server fails")
    func usesStaleResponse() throws {
        #expect(try fetchCached(maximumAge: 60) == "ok")
        transport.response.withLock { $0.status = 500 }
        try simulation.advance(by: 3600)
        #expect(try fetchCached(maximumAge: 60, staleIfError: 7200) == "ok")
        #expect(throws: FeedError.status(500)) { try fetchCached(maximumAge: 60, staleIfError: 1800) }
    }
}
