import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Target selection")
struct TargetSelectionTests {
    private let probabilities: [DailyTarget.Goal: Double] = [
        .type("B738"): 0.99, .type("A320"): 0.9, .type("C172"): 0.98, .airline("SWA"): 0.97, .feature(.airliner): 1,
        .type("B77W"): 0.5, .type("GLF5"): 0.4, .airline("KAL"): 0.45, .feature(.widebody): 0.6, .type("DC3"): 0.05,
        .type("B744"): 0.2, .airline("CPA"): 0.1, .feature(.fourEngines): 0.24, .type("PA18"): 0.5,
    ]

    private func targets(on day: Int, seen: Set<ShortCode> = []) -> [DailyTarget] {
        TargetSelection(probabilities: probabilities, seenTypes: seen, day: LocalDay(number: day)).targets
    }

    @Test("chooses an easy, a medium and a hard target of different kinds")
    func choosesDifferentTargets() throws {
        for day in 0..<200 {
            let targets = targets(on: day)
            #expect(targets.map(\.difficulty) == [.easy, .medium, .hard])
            #expect(try #require(probabilities[targets[0].goal]) >= 0.65)
            #expect((0.25...0.65).contains(try #require(probabilities[targets[1].goal])))
            #expect(probabilities[targets[2].goal] ?? 0 <= 0.25)
            let kinds = targets.map { String($0.goal.key.prefix { $0 != ":" }) }
            #expect(Set(kinds).count == 3, "\(kinds)")
        }
    }

    @Test("chooses the same targets every time on the same day, and different ones on others")
    func isStable() {
        #expect(targets(on: 20_000) == targets(on: 20_000))
        #expect(Set((0..<60).map { targets(on: $0).map(\.goal) }).count > 12)
    }

    @Test("prefers types that the user has not seen, and never asks for small aircraft that are everywhere")
    func prefersUnseenTypes() {
        func count(of goal: DailyTarget.Goal, seen: Set<ShortCode>) -> Int {
            (0..<1000).count { day in targets(on: day, seen: seen).contains { $0.goal == goal } }
        }
        #expect(count(of: .type("B77W"), seen: ["GLF5"]) > 2 * count(of: .type("B77W"), seen: ["B77W"]))
        #expect(count(of: .type("C172"), seen: []) == 0)
        #expect(count(of: .type("PA18"), seen: []) == 0)
    }

    @Test("always finds something, even at a place without any traffic")
    func hasFallback() {
        let targets = TargetSelection(probabilities: [:], seenTypes: [], day: LocalDay(number: 1)).targets
        #expect(targets.map(\.goal) == [.feature(.airliner), .feature(.highAltitude), .newRareType])
    }

    @Test("stores goals in a form that can be read again")
    func encodesGoals() throws {
        let features = DailyTarget.Feature.allCases.map { DailyTarget.Goal.feature($0) }
        for goal in features + [.type("B738"), .airline("SWA"), .newRareType] {
            #expect(try JSONDecoder().decode(DailyTarget.Goal.self, from: JSONEncoder().encode(goal)) == goal)
        }
        #expect(DailyTarget.Goal(key: "feature:unknown") == nil)
        #expect(DailyTarget.Goal(key: "unknown") == nil)
    }

    @Test("knows which goals an aircraft reaches")
    func matchesAircraft() {
        let track = Track(.test { ($0.callsign, $0.type) = ("KAL017", "B748") })
        let goals = DailyTarget.Goal.goals(for: track, at: .feet(39_000))
        let features: [DailyTarget.Feature] = [.airliner, .widebody, .fourEngines, .highAltitude]
        #expect(goals == Set(features.map { .feature($0) } + [.type("B748"), .airline("KAL")]))
        #expect(DailyTarget.Goal.goals(for: Track(.test { $0.callsign = "N123AB" }), at: .ground).isEmpty)
        // With eight engines.
        #expect(
            !DailyTarget.Goal.goals(for: Track(.test { $0.type = "B52" }), at: .ground).contains(.feature(.fourEngines))
        )
    }

    @Test("knows which types are new and rare")
    func matchesRareTypes() {
        func isReached(with type: ShortCode, seen: Set<ShortCode>) -> Bool {
            DailyTarget.Goal.newRareType.isReached(by: Track(.test { $0.type = type }), at: .ground, seenTypes: seen)
        }
        #expect(isReached(with: "B52", seen: []))
        #expect(isReached(with: "DC3", seen: ["B52"]))
        #expect(!isReached(with: "DC3", seen: ["DC3"]))
        #expect(!isReached(with: "B744", seen: []), "It is only uncommon.")
        #expect(!isReached(with: "ZZZZ", seen: []))
    }
}
