import Foundation
import NearbyAircraftCore

/// The collection as the user sees it.
public struct CollectionOverview: Sendable {
    /// A type of aircraft, found or not.
    public struct Entry: Sendable, Identifiable {
        public let type: AircraftType
        /// `nil` if the type is missing.
        public let card: AircraftCard?

        public var id: ShortCode { type.code }

        public var state: CardFace.State {
            card.map { $0.firstSighting == nil ? .onRadar : .seen } ?? .missing
        }

        public var scarcity: AircraftType.Scarcity { card?.scarcity ?? type.scarcity }

        /// The first sighting, or the first contact if the user has not seen the type.
        public var contact: AircraftCard.Contact? { card?.firstSighting ?? card?.firstContact }
    }

    public struct SetProgress: Sendable, Identifiable {
        public let kind: CollectionSet
        public let entries: [Entry]

        public var id: CollectionSet { kind }
        public var seenCount: Int { entries.count { $0.state == .seen } }
        public var isComplete: Bool { seenCount == entries.count }
        /// From 0 to 1.
        public var fraction: Double { Double(seenCount) / Double(max(1, entries.count)) }
    }

    /// An airline or a country, and when an aircraft of it was in the area for the first time.
    public struct Visitor: Sendable, Identifiable {
        public let code: ShortCode
        public let date: Date

        public var id: ShortCode { code }
    }

    /// The types that the user has found, the latest one first.
    public let entries: [Entry]
    /// The one that is closest to completion is first.
    public let sets: [SetProgress]
    let poster: [PosterSection]
    /// The latest one is first.
    public let airlines: [Visitor]
    public let countries: [Visitor]
    public let points: Int
    /// The number of days in a row on which the user has seen an aircraft.
    public let streak: Int
    public let year: YearRing

    public var seenCount: Int { entries.count { $0.state == .seen } }
    /// Of the types on the poster.
    public var typeCount: Int { poster.reduce(0) { $0 + $1.entries.count } }

    /// - Parameters:
    ///   - bonusPoints: For the targets of the day that the user has reached, and for handoffs.
    ///   - isNorthern: Whether the user is on the half of the earth where it is summer in July.
    init(_ contents: CollectionContents, bonusPoints: Int, on date: Date, in timeZone: TimeZone, isNorthern: Bool) {
        func entry(for type: ShortCode) -> Entry? {
            Atlas.bundled.aircraftType(type).map { Entry(type: $0, card: contents.cards[type]) }
        }
        func visitors(_ dates: [ShortCode: Date]) -> [Visitor] {
            dates.map(Visitor.init).sorted { ($1.date, $0.code) < ($0.date, $1.code) }
        }
        entries = contents.cards.values.sorted { ($1.latestDate, $0.type) < ($0.latestDate, $1.type) }
            .compactMap { entry(for: $0.type) }
        sets = CollectionSet.allCases.map { SetProgress(kind: $0, entries: $0.types.compactMap(entry)) }
            .sorted { $0.fraction > $1.fraction }
        poster = Self.poster(with: contents.cards)
        airlines = visitors(contents.airlines)
        countries = visitors(contents.countries)
        points = contents.points + bonusPoints
        streak = contents.streak(on: date, in: timeZone)
        year = YearRing(contents.sightingDays, on: date, in: timeZone, isNorthern: isNorthern)
    }
}

extension AircraftCard {
    fileprivate var latestDate: Date { firstSighting?.date ?? firstContact.date }
}
