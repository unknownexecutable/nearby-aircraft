import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Decluttering")
struct DeclutteringTests {
    /// 7 points, the minimum distance on the screen.
    private let spacing: NauticalMiles = 7

    private func candidate(
        _ index: Int,
        x: Double,
        y: Double,
        _ type: ShortCode,
        isPinned: Bool = false,
        wasShown: Bool = false
    ) -> Decluttering.Candidate {
        Decluttering.Candidate(
            track: Track(.test(AircraftAddress(rawValue: UInt32(index * 7919 % 0xE00000 + 1))) { $0.type = type }),
            position: LocalPoint(x: x, y: y),
            isPinned: isPinned,
            wasShown: wasShown,
            isVisible: true
        )
    }

    private func randomCandidates(
        _ count: Int,
        pinned: Set<Int> = [],
        using random: inout SeededGenerator
    ) -> [Decluttering.Candidate] {
        (0..<count).map { index in
            candidate(
                index,
                x: .random(in: -150...150, using: &random),
                y: .random(in: -150...150, using: &random),
                ["C172", "EC35", "B738", "B744"][index % 4],
                isPinned: pinned.contains(index)
            )
        }
    }

    private func distance(_ a: Decluttering.Candidate, _ b: Decluttering.Candidate) -> NauticalMiles {
        hypot(a.position.x - b.position.x, a.position.y - b.position.y)
    }

    @Test("keeps the distance, and leaves out an aircraft only for a more important one", arguments: [0, 1, 50, 3000])
    func keepsDistance(count: Int) {
        var random = SeededGenerator(seed: 61)
        let candidates = randomCandidates(count, pinned: [0, 500, 1000], using: &random)
        let selection = Decluttering.select(candidates, milesPerPoint: 1)
        let selected = Set(selection.map(\.track.address))
        #expect(selected.count == selection.count)
        for candidate in candidates {
            let neighbors = selection.filter {
                $0.track.address != candidate.track.address && distance($0, candidate) < spacing
            }
            if candidate.isPinned {
                #expect(selected.contains(candidate.track.address))
            } else if selected.contains(candidate.track.address) {
                #expect(neighbors.allSatisfy { $0.isPinned })
            } else {
                let priority = candidate.track.mapPriority
                #expect(neighbors.contains { $0.isPinned || $0.track.mapPriority >= priority })
            }
        }
    }

    @Test("places the most important aircraft at the end, so that they are drawn on top")
    func sortsByPriority() {
        var random = SeededGenerator(seed: 64)
        let selection = Decluttering.select(randomCandidates(400, using: &random), milesPerPoint: 0.1)
        let priorities = selection.map { $0.track.mapPriority }
        #expect(priorities.count > 300)
        #expect(priorities == priorities.sorted())
    }

    @Test("does not flicker: nearly the same aircraft are selected after all have moved a little")
    func isStable() {
        var random = SeededGenerator(seed: 62)
        var candidates = randomCandidates(3000, using: &random)
        func select() -> Set<AircraftAddress> {
            Set(Decluttering.select(candidates, milesPerPoint: 1).map(\.track.address))
        }
        var shown = select()
        var changeCount = 0
        for _ in 0..<20 {
            candidates = candidates.enumerated().map { index, old in
                candidate(
                    index,
                    x: old.position.x + .random(in: -1...1, using: &random),
                    y: old.position.y + .random(in: -1...1, using: &random),
                    old.track.type,
                    wasShown: shown.contains(old.track.address)
                )
            }
            let selection = select()
            changeCount += selection.symmetricDifference(shown).count
            shown = selection
        }
        #expect(shown.count > 400)
        #expect(changeCount < 20 * shown.count / 10)
    }

    @Test("prefers aircraft in distress, then the military, then large aircraft")
    func ranksAircraft() {
        func priority(_ type: ShortCode, _ change: (inout PositionReport) -> Void = { _ in }) -> Int {
            var report = PositionReport.test { $0.type = type }
            change(&report)
            return Track(report).mapPriority
        }
        let priorities = [
            priority("C172") { ($0.squawk, $0.source) = (.emergency, .adsb) },
            priority("C172") { $0.isMilitary = true }, priority("B744"),
            priority("B77W"), priority("B738"), priority("GLF6"), priority("C172"),
            priority("B744") { $0.altitude = .ground },
        ]
        #expect(priorities == priorities.sorted(by: >))
        #expect(Set(priorities).count == priorities.count)
    }
}
