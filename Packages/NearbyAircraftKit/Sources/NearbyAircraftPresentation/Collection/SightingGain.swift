import Foundation
import NearbyAircraftCore

/// What the user reads after they have seen an aircraft, besides the points.
public enum SightingGain: Sendable, Hashable {
    /// It is the first aircraft of its type.
    case newType
    /// The user has seen the very same aircraft before.
    case meeting(Date)
    case target(DailyTarget)
    /// A friend had told the user about it.
    case tip(from: String)
    /// On how many days in a row the user has seen an aircraft.
    case streak(Int)
}

extension AppModel {
    /// Returns what the user has gained with a sighting, and the most special first.
    ///
    /// - Parameter senders: The friends who had told the user about the aircraft.
    public func gains(of sighting: Sighting, senders: [String]) -> [SightingGain] {
        var gains: [SightingGain] = sighting.isNewType ? [.newType] : []
        if let date = sighting.lastMeeting { gains.append(.meeting(date)) }
        gains += sighting.targets.map { .target($0) } + senders.map { .tip(from: $0) }
        if let collection, collection.streak > 1 { gains.append(.streak(collection.streak)) }
        return gains
    }

    /// Returns the points for a sighting, and for those who had told the user about it.
    public func points(for sighting: Sighting, senders: [String]) -> Int {
        sighting.points + senders.count * Handoff.points
    }
}
