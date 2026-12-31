import Foundation
import Testing

@testable import NearbyAircraftCore

@Suite("Server record")
struct ServerRecordTests {
    private let metered = RequestPolicy(server: "a", minimumInterval: 1, dailyQuota: 110)
    private let unmetered = RequestPolicy(server: "b", minimumInterval: 1)
    private let noon = Date(timeIntervalSince1970: 1_798_286_400)

    @Test("keeps the minimum interval, unless the clock was set back")
    func keepsInterval() {
        var record = ServerRecord()
        #expect(record.reserveRequest(unmetered, .immediate, at: noon) == nil)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 0.25) == 0.75)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 1) == nil)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon - 3600) == nil)
    }

    // MARK: Pauses

    @Test("doubles the pause after every further failure, up to 15 minutes")
    func backsOff() {
        var record = ServerRecord()
        var pauses: [Double] = []
        var now = noon
        for _ in 0..<8 {
            record.recordFailure(longestPause: 900, at: now)
            pauses.append(record.reserveRequest(unmetered, .routine, at: now) ?? 0)
            #expect(record.reserveRequest(unmetered, .immediate, at: now + 2) == nil, "The user can interrupt it.")
            now += 1000
        }
        #expect(pauses == [0, 60, 120, 240, 480, 900, 900, 900])
        record.recordSuccess(remainingRequests: nil, unmetered)
        #expect(record.reserveRequest(unmetered, .routine, at: now) == nil)
        #expect(record.failureCount == 0)
    }

    @Test("always respects a pause that the server has asked for")
    func respectsRetryAfter() {
        var record = ServerRecord()
        record.recordRejection(retryAfter: 600, remainingRequests: nil, unmetered, at: noon)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 10) == 590)
        record.recordFailure(longestPause: 60, at: noon + 20)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 30) == 570, "A failure does not shorten it.")
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 601) == nil)

        // Even if the app would wait for longer by itself, requests of the user could interrupt that.
        record.recordRejection(retryAfter: 10, remainingRequests: nil, unmetered, at: noon + 700)
        for _ in 0..<5 { record.recordFailure(longestPause: 60, at: noon + 702) }
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 703) == 7)

        record.recordRejection(retryAfter: 5, remainingRequests: nil, unmetered, at: noon + 704)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 705) == 5)
        record.recordRejection(retryAfter: 60, remainingRequests: nil, unmetered, at: noon + 706)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 707) == 59)
    }

    @Test(
        "still has the pause that the server has asked for after it was joined with a record that does not know it",
        arguments: [false, true]
    )
    func keepsPauseOfOtherRecord(hasEarlierPause: Bool) {
        var first = ServerRecord()
        if hasEarlierPause {
            first.recordRejection(retryAfter: 60, remainingRequests: nil, unmetered, at: noon - 86_400)
        }
        var second = first
        first.recordRejection(retryAfter: 600, remainingRequests: nil, unmetered, at: noon)
        #expect(second.reserveRequest(unmetered, .immediate, at: noon + 10) == nil)
        for var record in [first.merging(second, at: noon + 20), second.merging(first, at: noon + 20)] {
            #expect(record.reserveRequest(unmetered, .immediate, at: noon + 20) == 580)
        }
    }

    @Test("prefers a record with a problem of today to one with a pause of yesterday")
    func ignoresOldPause() {
        var (first, second) = (ServerRecord(), ServerRecord())
        first.recordRejection(retryAfter: 600, remainingRequests: nil, unmetered, at: noon - 86_400)
        #expect(second.reserveRequest(unmetered, .immediate, at: noon) == nil)
        for _ in 0..<5 { second.recordFailure(longestPause: 60, at: noon + 1) }
        for var record in [first.merging(second, at: noon + 2), second.merging(first, at: noon + 2)] {
            #expect(record.reserveRequest(unmetered, .routine, at: noon + 2) == 59)
        }
    }

    @Test("does not end a pause that the server has asked for when a request succeeds that was sent before it")
    func ignoresOldSuccess() {
        var record = ServerRecord()
        record.recordRejection(retryAfter: 600, remainingRequests: nil, unmetered, at: noon)
        record.recordSuccess(remainingRequests: nil, unmetered)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon + 10) == 590)
    }

    @Test("limits the pause of a server without a quota to an hour")
    func limitsPauses() {
        var record = ServerRecord()
        record.recordRejection(retryAfter: 86_400, remainingRequests: nil, unmetered, at: noon)
        #expect(record.reserveRequest(unmetered, .immediate, at: noon) == 3600)
    }

    @Test("does not wait for a day if the user sets the clock back during a pause")
    func survivesClockChange() {
        var record = ServerRecord()
        let yesterday = noon - 86_400
        record.recordRejection(retryAfter: 600, remainingRequests: nil, unmetered, at: noon)
        #expect(record.reserveRequest(unmetered, .immediate, at: yesterday) == nil)
        record.recordRejection(retryAfter: 300, remainingRequests: nil, unmetered, at: yesterday)
        #expect(record.reserveRequest(unmetered, .immediate, at: yesterday + 10) == 290)
    }

    // MARK: Daily quota

    @Test("waits for the next day when only the reserve is left")
    func keepsQuota() {
        var record = ServerRecord()
        for index in 0..<100 {
            #expect(record.reserveRequest(metered, .immediate, at: noon + Double(index) * 2) == nil)
        }
        #expect(record.reserveRequest(metered, .immediate, at: noon + 300) == 42_900)
        #expect(record.reserveRequest(metered, .immediate, at: noon + 43_200) == nil)
        #expect(record.requestCount == 1)
    }

    @Test("spreads routine requests over the day")
    func spreadsRequests() {
        var record = ServerRecord()
        let midnight = noon - 43_200
        var requestsPerQuarter = [0, 0, 0, 0]
        for second in stride(from: 0.0, to: 86_400, by: 60)
        where record.reserveRequest(metered, .routine, at: midnight + second) == nil {
            requestsPerQuarter[Int(second / 21_600)] += 1
        }
        #expect(requestsPerQuarter.reduce(0, +) == 100)
        #expect(requestsPerQuarter.dropFirst().allSatisfy { (21...24).contains($0) })
        #expect(requestsPerQuarter[0] > 25, "The first ones may follow in quick succession.")
    }

    @Test("counts the requests of others, which only the server knows")
    func correctsCount() {
        var record = ServerRecord()
        #expect(record.reserveRequest(metered, .immediate, at: noon) == nil)
        record.recordSuccess(remainingRequests: 11, metered)
        #expect(record.reserveRequest(metered, .immediate, at: noon + 2) == nil)
        #expect(record.reserveRequest(metered, .immediate, at: noon + 4) != nil)
        record.recordSuccess(remainingRequests: 80, metered)
        #expect(record.requestCount == 100, "An old response does not make the count smaller.")
    }
}
