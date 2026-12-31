import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Ring of the year")
struct YearRingTests {
    private static let timeZone = TimeZone(secondsFromGMT: -8 * 3600) ?? .gmt
    /// July 2, 2026 at noon, in the middle of the year.
    private static let summer = Date(timeIntervalSince1970: 1_783_022_400)

    private func ring(_ days: [Int], on date: Date = summer) -> YearRing {
        let today = LocalDay(date, in: Self.timeZone)
        return YearRing(Set(days.map(today.advanced)), on: date, in: Self.timeZone)
    }

    @Test("only counts the days of this year")
    func countsThisYear() {
        #expect(ring([]).litDayCount == 0)
        #expect(!ring([-1]).isTodayLit)
        let ring = ring([0, -1, -2, -400, -200])
        #expect(ring.litDayCount == 3)
        #expect(ring.isTodayLit)
    }

    @Test("has the middle of the year at the bottom")
    func isClockwise() throws {
        let marks = ring([0]).drawing.shapes.filter { $0.style == .line(width: 1.5) }
        let end = try #require(marks.first?.elements.last?.end)
        #expect(marks.count == 1)
        #expect(abs(end.x - 120) < 3)
        #expect(end.y > 220)
    }

    @Test("is golden in summer and blue in winter")
    func hasSeasons() throws {
        func color(on date: Date) throws -> SIMD3<Double> {
            try #require(ring([0], on: date).drawing.shapes.last { $0.style == .line(width: 1.5) }?.color.components)
        }
        let (summer, winter) = (try color(on: Self.summer), try color(on: Self.summer + 180 * 86_400))
        #expect(summer.x > summer.z)
        #expect(winter.z > winter.x)
    }

    @Test("stays within its frame")
    func fits() {
        let points = ring(Array(-150...0)).drawing.shapes.flatMap(\.elements).compactMap(\.end)
        #expect(points.allSatisfy { CGRect(origin: .zero, size: YearRing.size).contains($0) })
    }
}
