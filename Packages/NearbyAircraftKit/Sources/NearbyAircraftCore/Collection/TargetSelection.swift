import Foundation

/// Chooses the targets of a day, so that an easy, a medium and a hard one are possible at the place of the user.
struct TargetSelection {
    /// How likely an aircraft with each goal is in view on a day, from 0 to 1.
    let probabilities: [DailyTarget.Goal: Double]
    let seenTypes: Set<ShortCode>
    let day: LocalDay

    /// Returns one target for each difficulty.
    var targets: [DailyTarget] {
        var targets: [DailyTarget] = []
        for difficulty in DailyTarget.Difficulty.allCases {
            let candidates = candidates(for: difficulty).filter { goal in !targets.contains { $0.goal == goal } }
            // Three types would be less interesting than a type, an airline and something else.
            let others = candidates.filter { goal in !targets.contains { $0.goal.isSameKind(as: goal) } }
            let goal = choose(from: others) ?? choose(from: candidates) ?? .newRareType
            targets.append(DailyTarget(goal: goal, difficulty: difficulty))
        }
        return targets
    }

    private func candidates(for difficulty: DailyTarget.Difficulty) -> [DailyTarget.Goal] {
        let range =
            switch difficulty {
            case .easy: 0.65...1
            case .medium: 0.25...0.65
            case .hard: 0.01...0.25
            }
        let goals = probabilities.filter { range.contains($0.value) && $0.key.isInteresting }.map(\.key)
        switch difficulty {
        case .easy: return goals.isEmpty ? [.feature(.airliner)] : goals
        case .medium: return goals.isEmpty ? [.feature(.highAltitude)] : goals
        case .hard: return goals + [.newRareType]
        }
    }

    /// Chooses the same goal every time on the same day. Types that the user has not seen yet are more likely.
    private func choose(from goals: [DailyTarget.Goal]) -> DailyTarget.Goal? {
        goals.max { rank($0) < rank($1) }
    }

    private func rank(_ goal: DailyTarget.Goal) -> Double {
        let weight = if case .type(let type) = goal, !seenTypes.contains(type) { 3.0 } else { 1.0 }
        return pow(StableHash.fraction(of: "\(day.number) \(goal.key)"), 1 / weight)
    }
}

extension DailyTarget.Goal {
    /// Small aircraft that are everywhere are no reason to look up.
    fileprivate var isInteresting: Bool {
        guard case .type(let code) = self, let type = Atlas.bundled.aircraftType(code) else { return true }
        return ![.lightSingle, .lightTwin].contains(type.airframe) || type.scarcity >= .rare
    }

    fileprivate func isSameKind(as other: Self) -> Bool {
        switch (self, other) {
        case (.type, .type), (.airline, .airline), (.feature, .feature), (.newRareType, .newRareType): true
        default: false
        }
    }
}

/// Unlike the hash values of Swift, these are the same every time and on every device.
enum StableHash {
    /// Returns a number from 0 to 1.
    static func fraction(of text: String) -> Double {
        // FNV-1a, and then a step that spreads the differences between similar texts over all bits.
        var hash = text.utf8.reduce(0xCBF2_9CE4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        hash = (hash ^ (hash >> 32)) &* 0xD6E8_FEB8_6659_FD93
        return Double((hash ^ (hash >> 32)) >> 11) / Double(1 << 53)
    }
}
