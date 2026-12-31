import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("History of a flight")
struct HistoryPointTests {
    @Test("knows where the aircraft was closest to a moment, also before the first point and after the last one")
    func findsClosestPoint() throws {
        let history = [0.0, 10, 30].map { HistoryPoint(Track(.test(after: $0))) }
        let start = try #require(history.first).timestamp
        #expect(history.closest(to: start - 100) == history[0])
        #expect(history.closest(to: start + 4) == history[0])
        #expect(history.closest(to: start + 19) == history[1])
        #expect(history.closest(to: start + 21) == history[2])
        #expect(history.closest(to: start + 900) == history[2])
        #expect([HistoryPoint]().closest(to: start) == nil)
    }
}
