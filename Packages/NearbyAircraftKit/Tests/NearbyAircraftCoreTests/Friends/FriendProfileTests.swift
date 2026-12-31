import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Friend profile")
struct FriendProfileTests {
    private static let start = Date(timeIntervalSince1970: 1_798_315_200)

    private static func profile(points: Int, week: Int, weekPoints: Int, _ handoffs: [Handoff] = []) -> FriendProfile {
        FriendProfile(
            id: "robin",
            device: UUID(),
            name: "Robin",
            points: points,
            typeCount: points,
            streak: 0,
            weekPoints: weekPoints,
            week: week,
            finds: [],
            place: nil,
            handoffs: handoffs,
            takenHandoffs: []
        )
    }

    private static func handoff(after delay: Seconds) -> Handoff {
        Handoff(
            id: UUID(),
            recipient: "alex",
            aircraft: .test,
            name: "UAL1",
            type: "B738",
            viewDate: start + delay,
            azimuth: 270
        )
    }

    @Test("joins the largest collection, the best days of the current week, and the handoffs of all devices")
    func merges() throws {
        let (first, second, third) = (Self.handoff(after: 60), Self.handoff(after: 120), Self.handoff(after: 180))
        let old = Self.profile(points: 50, week: 9, weekPoints: 40, [second])
        let current = Self.profile(points: 20, week: 10, weekPoints: 5, [third, first])
        for profiles in [[old, current], [current, old]] {
            let merged = try #require(FriendProfile.merging(profiles))
            #expect(merged.points == 50 && merged.typeCount == 50)
            #expect(merged.points(inWeek: 10) == 5)
            #expect(merged.points(inWeek: 11) == 0)
            #expect(merged.handoffs == [first, second, third])
        }
        #expect(FriendProfile.merging([]) == nil)
    }

    @Test("contains everything right after a launch, even if nothing else has loaded it")
    func loadsEverything() throws {
        let device = try TestDevice()
        let handoff = Self.handoff(after: 60)
        let core = device.makeCore()
        try device.simulation.run {
            try await core.handoffs.add(handoff)
            try await core.handoffs.take(UUID())
            try await core.dailyTargets.merge([LocalDay(Self.start, in: .losAngeles): [.hard]])
        }
        let next = device.makeCore()
        try device.simulation.run {
            let profile = try #require(await next.profile("robin", on: UUID(), name: "Robin", sharesPlace: false))
            #expect(profile.handoffs == [handoff])
            #expect(profile.takenHandoffs.count == 1)
            #expect(profile.points == 20 + Handoff.points)
            #expect(profile.weekPoints == profile.points)
        }
    }
}
