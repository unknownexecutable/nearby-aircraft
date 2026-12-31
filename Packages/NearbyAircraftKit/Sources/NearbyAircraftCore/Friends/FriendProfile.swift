import Foundation

/// What a user shares with their friends. Every device of the user writes only its own profile, so there are no conflicts.
public struct FriendProfile: Sendable, Codable, Hashable, Identifiable {
    /// A type of aircraft for which the user has got a card.
    ///
    /// Anybody can look up where an aircraft was at a certain second. With the times of some finds, the friends could calculate
    /// where the user lives, so they only get to know the day.
    package struct Find: Sendable, Codable, Hashable {
        package let type: ShortCode
        package let day: LocalDay
    }

    /// The same on all devices of the user.
    public let id: String
    package let device: UUID
    public var name: String
    /// For everything that the user has ever collected.
    public var points: Int
    public var typeCount: Int
    /// On how many days in a row the user has seen an aircraft.
    public var streak: Int
    /// The points since Monday for what the user has done themselves, and the number of that week.
    var weekPoints: Int
    var week: Int
    /// The latest one is first.
    package var finds: [Find]
    /// Where the user observes the sky, to about six miles. `nil` if they do not want to share it.
    package var place: Coordinate?
    /// The aircraft that the user has handed off.
    package var handoffs: [Handoff]
    /// The handoffs of friends whose aircraft the user has seen.
    package var takenHandoffs: [Handoff.ID]

    fileprivate static let maximumFindCount = 30
}

extension FriendProfile {
    /// Returns the points in a week. In the first days of a week, a profile can still be from the last one.
    package func points(inWeek week: Int) -> Int { week == self.week ? weekPoints : 0 }

    /// Whether the app of the user is still there. As long as iOS wakes it up now and then, it shares something every week.
    package func isActive(inWeek week: Int) -> Bool { week - self.week <= 4 }

    /// Joins the profiles of a user from several devices and groups. The devices join their collections as well, but not at the
    /// same time, so the largest one counts.
    package static func merging(_ profiles: [FriendProfile]) -> FriendProfile? {
        let order: (FriendProfile, FriendProfile) -> Bool = {
            ($0.points, $0.device.uuidString) < ($1.points, $1.device.uuidString)
        }
        guard var result = profiles.max(by: order) else { return nil }
        for profile in profiles where (profile.week, profile.weekPoints) > (result.week, result.weekPoints) {
            (result.week, result.weekPoints) = (profile.week, profile.weekPoints)
        }
        result.handoffs = Set(profiles.flatMap(\.handoffs)).sorted {
            ($0.viewDate, $0.id.uuidString) < ($1.viewDate, $1.id.uuidString)
        }
        result.takenHandoffs = Set(profiles.flatMap(\.takenHandoffs)).sorted { $0.uuidString < $1.uuidString }
        return result
    }
}

extension AircraftCore {
    /// The points for everything in the collection, for all targets that have been reached and for all handoffs. 0 until they
    /// have been loaded.
    package var points: Int {
        let bonuses = Array(dailyTargets.points.value.values) + handoffs.contents.value.points.values
        return (collection.contents.value?.points ?? 0) + bonuses.reduce(0, +)
    }

    /// Returns what the friends of the user get to know, or `nil` if the collection cannot be loaded.
    package func profile(
        _ id: FriendProfile.ID,
        on device: UUID,
        name: String,
        sharesPlace: Bool
    ) async -> FriendProfile? {
        await collection.load()
        await dailyTargets.load()
        await handoffs.load()
        guard let contents = collection.contents.value else { return nil }
        let (date, timeZone) = (environment.clock.date, environment.timeZone)
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        let week = LocalDay(date, in: timeZone).week
        let monday = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        let bonuses = Array(dailyTargets.points.value) + Array(handoffs.contents.value.points)

        let finds = contents.cards.values.map { card in
            FriendProfile.Find(type: card.type, day: LocalDay(card.firstContact.date, in: timeZone))
        }.sorted { ($0.day, $0.type) > ($1.day, $1.type) }
        let log = handoffs.contents.value
        return FriendProfile(
            id: id,
            device: device,
            name: name,
            points: points,
            typeCount: contents.cards.count,
            streak: contents.streak(on: date, in: timeZone),
            weekPoints: contents.sightingPoints(since: monday)
                + bonuses.reduce(0) { $1.key.week == week ? $0 + $1.value : $0 },
            week: week,
            finds: Array(finds.prefix(FriendProfile.maximumFindCount)),
            place: sharesPlace ? ownLocation?.rounded(stepsPerDegree: 10) : nil,
            handoffs: log.sent,
            takenHandoffs: log.taken.keys.sorted { $0.uuidString < $1.uuidString }
        )
    }
}
