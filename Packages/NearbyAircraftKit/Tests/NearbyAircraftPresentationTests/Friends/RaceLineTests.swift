import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Line of the weekly race")
struct RaceLineTests {
    private func standing(share: Double, _ find: ShortCode?) -> FriendsModel.Standing {
        let profile = FriendProfile(
            id: "a",
            device: UUID(),
            name: "Alex",
            points: 0,
            typeCount: 0,
            streak: 0,
            weekPoints: 0,
            week: 0,
            finds: [],
            place: nil,
            handoffs: [],
            takenHandoffs: []
        )
        let type = find.flatMap { Atlas.bundled.aircraftType($0) }
        return .init(profile: profile, rank: 1, points: 0, share: share, bestFind: type, isUser: true)
    }

    @Test("stays inside of its area, wherever the aircraft is", arguments: [0.0, 0.3, 1], ["A388", "C172", nil])
    func fits(share: Double, find: ShortCode?) {
        let area = CGRect(origin: .zero, size: RaceLine.size).insetBy(dx: -1, dy: -1)
        let points = RaceLine(of: standing(share: share, find)).drawing.shapes.flatMap(\.elements).flatMap(\.points)
        #expect(points.allSatisfy { area.contains($0) })
    }

    @Test("leads farther to the right for those with more points")
    func isLonger() {
        let positions = [0.0, 0.2, 0.9, 1].map { RaceLine.position(of: $0) }
        #expect(positions == positions.sorted())
        let end: Double = RaceLine.size.width - 10
        #expect(positions[3] == end)
    }

    @Test("has seven days, from Monday to Sunday")
    func remainingDays() throws {
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // December 28, 2026 is a Monday.
        let monday = LocalDay(Date(timeIntervalSince1970: 1_798_488_000), in: zone)
        #expect((0..<8).map { monday.advanced(by: $0).remainingDaysInWeek } == [7, 6, 5, 4, 3, 2, 1, 7])
        #expect(monday.advanced(by: 6).week == monday.week)
        #expect(monday.advanced(by: 7).week == monday.week + 1)
    }
}
