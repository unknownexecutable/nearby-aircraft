import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Whether the receiver of the user delivers aircraft, or why it does not.
public enum ReceiverStatus: Sendable, Hashable {
    case connecting
    /// - Parameter aircraftCount: The number of aircraft whose position is known.
    case receiving(aircraftCount: Int)
    /// What the user has typed is not an address.
    case invalidAddress
    /// A device responds, but not with a current list of aircraft.
    case noList
    /// The device of the user is offline, or iOS does not let the app use the local network.
    case noNetworkAccess
    /// The address does not belong to the local network. iOS only accepts it with `https`.
    case insecureAddress
    case unreachable

    /// - Parameter failures: One for each place where the list could have been. The one that says the most counts.
    init(_ failures: [any Error]) {
        let codes = failures.compactMap { ($0 as? URLError)?.code }
        self =
            if failures.isEmpty {
                .invalidAddress
            } else if failures.contains(where: { !($0 is URLError) && !($0 is TimeoutError) }) {
                .noList
            } else if codes.contains(.appTransportSecurityRequiresSecureConnection) {
                .insecureAddress
            } else if codes.contains(.notConnectedToInternet) {
                .noNetworkAccess
            } else {
                .unreachable
            }
    }
}

/// Loads the aircraft that the user receives with an antenna of their own.
///
/// It is their own device, so the requests need none of the limits of the ``RequestGateway``.
actor ReceiverPoller {
    /// What the user has typed. Empty if they have no receiver.
    nonisolated let address: AsyncCurrentValue<String>
    /// `nil` if the user has no receiver.
    nonisolated let status = AsyncCurrentValue<ReceiverStatus?>(nil)

    private let transport: any HTTPTransport
    private let tracks: TrackStore
    private let connections: AsyncCurrentValue<Int>
    private let environment: CoreEnvironment

    /// What is known about the receiver.
    private struct Receiver {
        let address: String
        /// Where its list can be. Only one place as soon as it has been found.
        var listURLs: [URL]
        /// In a row.
        var failureCount = 0

        /// How long to wait after a failure.
        var pause: Seconds {
            // The device may be starting. After some minutes, the user is probably not at home.
            failureCount < 10 ? min(30, exp2(Double(failureCount))) : 300
        }

        init(_ address: String) {
            self.address = address
            listURLs = ReceiverAddress(address).listURLs
        }
    }

    private struct NoListError: Error { let failures: [any Error] }

    /// The list changes every second. In between, the predictions are accurate enough.
    private static let interval: Seconds = 2
    private static let timeout: Seconds = 4

    /// - Parameter connections: See ``RequestGateway/connections``.
    init(
        address: String,
        transport: any HTTPTransport,
        tracks: TrackStore,
        connections: AsyncCurrentValue<Int>,
        environment: CoreEnvironment
    ) {
        self.address = AsyncCurrentValue(address)
        self.transport = transport
        self.tracks = tracks
        self.connections = connections
        self.environment = environment
    }

    /// Loads the list again and again until the task is cancelled.
    func run(dataUsage: @Sendable () -> DataUsage) async {
        var receiver = Receiver(address.value)
        if !receiver.address.isEmpty { status.send(.connecting) }
        while !Task.isCancelled {
            let (address, connection) = (address.revision, connections.revision.number)
            if address.value != receiver.address {
                receiver = Receiver(address.value)
                status.send(address.value.isEmpty ? nil : .connecting)
                // The user may still be typing.
                await self.address.waitForChange(after: address.number, timeout: 1, environment.clock)
                if self.address.revision.number != address.number { continue }
            }
            let pause = await load(from: &receiver) * dataUsage().intervalFactor
            await environment.waitForChange(
                of: self.address,
                after: address.number,
                or: connections,
                after: connection,
                timeout: pause
            )
        }
    }

    /// Returns how long to wait before the next attempt.
    private func load(from receiver: inout Receiver) async -> Seconds {
        if receiver.address.isEmpty { return 3600 }
        do {
            let (url, scan) = try await firstList(at: receiver.listURLs)
            (receiver.listURLs, receiver.failureCount) = ([url], 0)
            guard address.value == receiver.address else { return 0 }
            await tracks.ingest(scan)
            status.sendIfChanged(.receiving(aircraftCount: scan.reports.count))
            return Self.interval
        } catch {
            if Task.isCancelled { return 0 }
            let failureCount = receiver.failureCount + 1
            // After an update of its software, the list can be in another place.
            receiver = Receiver(receiver.address)
            receiver.failureCount = failureCount
            // A single failure happens often and says little.
            if failureCount > 1 || status.value == .connecting {
                status.sendIfChanged(ReceiverStatus((error as? NoListError)?.failures ?? [error]))
            }
            return receiver.pause
        }
    }

    /// Loads the list once, if the user has a receiver. Returns whether it is available.
    func loadOnce() async -> Bool {
        guard let (_, scan) = try? await firstList(at: ReceiverAddress(address.value).listURLs) else { return false }
        await tracks.ingest(scan)
        return true
    }

    /// Asks in all places at once. The first list counts.
    ///
    /// - Throws: ``NoListError``
    private func firstList(at urls: [URL]) async throws -> (URL, TrafficScan) {
        try await withThrowingTaskGroup(of: (URL, TrafficScan).self) { group in
            for url in urls { group.addTask { (url, try await self.list(at: url)) } }
            defer { group.cancelAll() }
            var failures: [any Error] = []
            while let result = await group.nextResult() {
                switch result {
                case .success(let list): return list
                case .failure(let error): failures.append(error)
                }
            }
            throw NoListError(failures: failures)
        }
    }

    private func list(at url: URL) async throws -> TrafficScan {
        var request = URLRequest(url: url)
        request.timeoutInterval = Self.timeout
        let sent = environment.clock.now
        let (body, response) = try await environment.withTimeout(Self.timeout) { [transport, request] in
            try await transport.data(for: request)
        }
        guard response.statusCode == 200 else { throw FeedError.status(response.statusCode) }
        return try TrafficScan(body, response, from: nil, coverage: nil, sent: sent, environment.clock)
    }
}
