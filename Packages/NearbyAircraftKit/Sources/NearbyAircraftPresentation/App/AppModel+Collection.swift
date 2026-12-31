import Foundation
import NearbyAircraftCore

extension AppModel {
    /// `nil` until the collection has been loaded.
    public var collection: CollectionOverview? {
        collectionContents.value.map { contents in
            CollectionOverview(
                contents,
                bonusPoints: (Array(targetPoints.value.values) + handoffLog.value.points.values).reduce(0, +),
                on: clock.date,
                in: core.environment.timeZone,
                isNorthern: core.ownLocation.map { $0.latitude >= 0 } ?? true
            )
        }
    }

    /// Returns what the user has collected of a type, or `nil` if there is no such type.
    public func collectionEntry(for type: ShortCode) -> CollectionOverview.Entry? {
        Atlas.bundled.aircraftType(type).map { type in
            CollectionOverview.Entry(type: type, card: collectionContents.value?.cards[type.code])
        }
    }

    // Siri and the search of the device also need the cards while the app is not open.

    /// Returns the cards of some types. Unknown types are missing.
    public func cards(of types: some Sequence<ShortCode>) async -> [CollectionOverview.Entry] {
        await core.collection.load()
        let cards = core.collection.contents.value?.cards ?? [:]
        return types.compactMap(Atlas.bundled.aircraftType).map { type in
            CollectionOverview.Entry(type: type, card: cards[type.code])
        }
    }

    /// Returns the cards of everything that the user has collected, the latest one first.
    public func collectedCards() async -> [CollectionOverview.Entry] {
        await core.collection.load()
        let cards = core.collection.contents.value?.cards ?? [:]
        return await self.cards(of: cards.keys).sorted {
            ($0.contact?.date ?? .distantPast) > ($1.contact?.date ?? .distantPast)
        }
    }

    /// Returns the cards of the types that the user can mean with a text, the most common one first.
    public func cards(matching text: String) async -> [CollectionOverview.Entry] {
        await cards(of: Atlas.bundled.aircraftTypes(matching: text).prefix(20).map(\.code))
    }

    /// Lets the user find their cards with the search of the device.
    func keepCardsFindable() async {
        var states: [ShortCode: CardFace.State] = [:]
        for await contents in core.collection.contents.values {
            let types = (contents?.cards ?? [:]).keys.sorted()
            let changedCards = await cards(of: types).filter { states[$0.id] != $0.state }
            guard !changedCards.isEmpty else { continue }
            await services.indexCards(changedCards)
            for card in changedCards { states[card.id] = card.state }
        }
    }

    /// Returns when the next aircraft comes into view with which the user can reach a target of the day.
    public func upcomingView(for target: DailyTarget, after time: Timestamp) -> UpcomingView? {
        let seenTypes = collectionContents.value?.seenTypes ?? []
        func isSuitable(_ track: Track) -> Bool {
            target.goal.isReached(by: track, at: track.altitude, seenTypes: seenTypes)
        }
        // What is close is known more exactly.
        return ownScene?.upcomingViews(after: time, where: isSuitable).first
            ?? expectedViews.value.first { $0.time > time && isSuitable($0.track) }
    }

    /// The aircraft of types that the user has not seen yet and that will come into view, the next one first.
    public func expectedNewTypes(after time: Timestamp) -> [UpcomingView] {
        let seenTypes = collectionContents.value?.seenTypes ?? []
        return expectedViews.value.filter { view in
            view.time > time && Atlas.bundled.aircraftType(view.track.type) != nil
                && !seenTypes.contains(view.track.type)
        }
    }

    /// Whether the user can say that they see an aircraft.
    public func isInView(_ address: AircraftAddress, at time: Timestamp) -> Bool {
        guard let scene = ownScene, let flight = scene[address] else { return false }
        return scene.isInView(flight, at: time)
    }

    /// Adds an aircraft that the user sees to the collection, and shows what they have gained.
    public func addSighting(of address: AircraftAddress) async {
        do {
            let (sighting, senders) = try await recordSighting(of: address)
            page = .sighting(sighting, senders: senders)
        } catch is AircraftNotInViewError {
            problem = .notInView
        } catch {
            problem = .sightingNotStored
            core.environment.logError("The sighting cannot be stored: \(error)")
        }
    }

    /// Adds an aircraft that the user sees to the collection, also while the app is not open.
    ///
    /// - Returns: What they have gained, and the names of the friends who have told them about it.
    /// - Throws: ``AircraftNotInViewError``, or an error of the database.
    @discardableResult
    public func recordSighting(of address: AircraftAddress) async throws -> (sighting: Sighting, senders: [String]) {
        let sighting = try await core.addSighting(of: address)
        return (sighting, await didSee(address, sighting))
    }

    /// Takes back that the user has ever seen a type, for example because it was another one.
    public func removeSightings(of type: ShortCode) async throws {
        try await core.removeSightings(of: type)
        if latestSighting?.sighting.type == type { latestSighting = nil }
        forgetAircraft(of: type)
        friends.startSynchronization()
    }

    /// Tells the friends about a sighting. Returns the names of those who have handed the aircraft off.
    @discardableResult
    func didSee(_ address: AircraftAddress, _ sighting: Sighting) async -> [String] {
        latestSighting = (address, sighting)
        let senders = await friends.takeOver(address)
        friends.startSynchronization()
        return senders.map(\.name)
    }
}

extension DailyTarget {
    /// Returns where the target leads: to an aircraft with which the user can reach it, or to the card of its type.
    /// - Parameter view: When the user can reach it next.
    public func page(_ view: UpcomingView?) -> AppModel.Page? {
        if solution == nil, let view { return .aircraft(view.id) }
        return if case .type(let type) = goal { .card(type) } else { nil }
    }
}
