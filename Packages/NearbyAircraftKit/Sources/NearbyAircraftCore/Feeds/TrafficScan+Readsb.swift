import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension TrafficScan {
    /// A list that is older than this is not a current one, but a copy that some cache has kept.
    private static let maximumListAge: Seconds = 90

    /// Reads a response in the format of readsb that has just arrived.
    ///
    /// - Parameters:
    ///   - provider: `nil` for the receiver of the user.
    ///   - coverage: The area of the query, or `nil` if there was none.
    ///   - sent: When the request was sent.
    /// - Throws: ``FeedError/invalidResponse``, or a `DecodingError`.
    init(
        _ body: Data,
        _ response: HTTPURLResponse,
        from provider: FeedProvider?,
        coverage: CoverageArea?,
        sent: Timestamp,
        _ clock: CoreClock
    ) throws {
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
        self.init(
            provider: provider,
            coverage: coverage,
            timestamp: time,
            reports: list.reports(at: time, around: coverage)
        )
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
