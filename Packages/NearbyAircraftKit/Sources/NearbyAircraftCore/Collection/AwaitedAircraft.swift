/// What the user is waiting for: aircraft of types that they have not seen yet, and those that the targets of the day ask for.
package struct AwaitedAircraft: Sendable {
    private let seenTypes: Set<ShortCode>
    private let goals: [DailyTarget.Goal]

    init(_ contents: CollectionContents?, _ targets: [DailyTarget]) {
        seenTypes = contents?.seenTypes ?? []
        // Nobody has to wait for an easy one.
        goals = targets.filter { $0.solution == nil && $0.difficulty != .easy }.map(\.goal)
    }

    /// - Parameter scarcity: New types that are more common are not worth waiting for.
    package func contains(_ track: Track, ofTypesAtLeast scarcity: AircraftType.Scarcity) -> Bool {
        if let type = Atlas.bundled.aircraftType(track.type), type.scarcity >= scarcity, !seenTypes.contains(type.code)
        {
            return true
        }
        return reachesTarget(track)
    }

    func reachesTarget(_ track: Track) -> Bool {
        goals.contains { $0.isReached(by: track, at: track.altitude, seenTypes: seenTypes) }
    }
}

extension AircraftCore {
    package var awaitedAircraft: AwaitedAircraft {
        AwaitedAircraft(collection.contents.value, dailyTargets.targets.value)
    }
}
