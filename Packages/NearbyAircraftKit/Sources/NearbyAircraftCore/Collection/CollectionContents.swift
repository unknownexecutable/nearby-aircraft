import Foundation

/// Everything that the user has collected.
public struct CollectionContents: Sendable, Equatable {
    package internal(set) var cards: [ShortCode: AircraftCard] = [:]
    /// When an aircraft of each airline came into the area for the first time. The keys are ICAO codes.
    package internal(set) var airlines: [ShortCode: Date] = [:]
    /// The same for the countries in which the aircraft are registered. The keys are two-letter codes.
    package internal(set) var countries: [ShortCode: Date] = [:]
    /// The days on which the user has seen an aircraft, as they were at that place.
    package internal(set) var sightingDays: Set<LocalDay> = []

    package init() {}

    /// The types of which the user has seen an aircraft.
    package var seenTypes: Set<ShortCode> { Set(cards.values.filter { $0.firstSighting != nil }.map(\.type)) }

    // MARK: Points

    /// For everything in the collection.
    package var points: Int {
        airlines.count + 2 * countries.count + cards.values.reduce(0) { $0 + $1.scarcity.points }
            + sightingPoints(since: .distantPast)
    }

    /// For the types that the user has seen for the first time since a date.
    ///
    /// What comes into the area needs nothing but an open app, so it does not count in a comparison.
    package func sightingPoints(since date: Date) -> Int {
        cards.values.filter { card in card.firstSighting.map { $0.date >= date } ?? false }
            .reduce(0) { $0 + 2 * $1.scarcity.points }
    }

    // MARK: Streak

    /// Returns on how many days in a row the user has seen an aircraft, up to today or yesterday. One day a week may be missing.
    package func streak(on date: Date, in timeZone: TimeZone) -> Int {
        let today = LocalDay(date, in: timeZone)
        var streak = 0
        var lastGap: LocalDay?
        // Today is not over yet.
        var day = sightingDays.contains(today) ? today : today.advanced(by: -1)
        while true {
            if sightingDays.contains(day) {
                streak += 1
            } else {
                if lastGap.map({ day.distance(to: $0) < 7 }) ?? false { break }
                lastGap = day
            }
            day = day.advanced(by: -1)
        }
        return streak
    }
}

extension AircraftType.Scarcity {
    /// For the first contact with a type. Seeing it is worth twice as many again.
    fileprivate var points: Int {
        switch self {
        case .common: 1
        case .uncommon: 3
        case .rare: 10
        case .veryRare: 30
        }
    }
}
