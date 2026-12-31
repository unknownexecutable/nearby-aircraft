import Foundation
import NearbyAircraftCore

/// The answer to a question about the sky.
public enum SkyAnswer<Aircraft: Sendable>: Sendable {
    /// - Parameters:
    ///   - aircraft: `nil` if there is none.
    ///   - isLocationCurrent: `false` if only the location of the last session is known.
    case aircraft(Aircraft?, isLocationCurrent: Bool)
    case locationDenied
    case locationUnknown
    case noConnection
    /// The app shows the sky above a friend, and not that of the user.
    case visitingFriend
}

// The user can ask these questions without opening the app, for example with the Action button.

extension AppModel {
    /// Finds the closest aircraft that flies. While the app is open, it is the highlighted one.
    public func findClosestAircraft() async -> SkyAnswer<NearbyFlight> {
        await answer {
            let time = self.clock.now
            guard let scene = self.core.ownScene,
                let closest = scene.closestAircraft(at: time, previous: self.closestAircraft),
                let flight = scene.nearbyFlight(closest, at: time), !flight.altitude.isGround
            else { return nil }
            return flight
        }
    }

    /// Finds the aircraft that the user has most likely just heard.
    public func findHeardAircraft() async -> SkyAnswer<HeardAircraft> {
        await answer {
            await self.core.heardAircraft()?.first { $0.level > self.settings.listeningPlace.audibleLevel }
        }
    }

    /// Finds what the user is looking at, the closest aircraft first.
    ///
    /// - Parameter labels: What visual intelligence recognizes in the picture of the camera.
    public func findVisibleAircraft(labels: [String]) async -> [AircraftSummary] {
        let words = labels.flatMap { SearchQuery($0).words }
        guard words.contains(where: Self.wordsForSky.contains), case .aircraft = await findClosestAircraft() else {
            return []
        }
        return await nearbySummaries().filter(\.isInView)
    }

    private static let wordsForSky: Set = [
        "SKY", "CLOUD", "CLOUDS", "AIRCRAFT", "AIRPLANE", "PLANE", "AIRLINER", "JET", "BIPLANE", "GLIDER", "HELICOPTER",
        "CONTRAIL",
    ]

    /// Loads the traffic if necessary.
    private func answer<Aircraft>(with find: () async -> Aircraft?) async -> SkyAnswer<Aircraft> {
        readStorage()
        guard !isVisitingFriend else { return .visitingFriend }
        let isLocationCurrent = await updateLocationOnce()
        do {
            // While the app is not open, the scene can be that of another place.
            let isUpToDate = isInForeground && core.surroundingsCoverage.value == .complete
            if !isUpToDate { _ = try await core.refresh(for: .question, timeout: 15) }
        } catch LocationError.denied {
            return .locationDenied
        } catch LocationError.unknown {
            return .locationUnknown
        } catch {
            return .noConnection
        }
        return .aircraft(await find(), isLocationCurrent: isLocationCurrent)
    }

    /// Returns whether the location is known now.
    private func updateLocationOnce() async -> Bool {
        // While the app is open, the location is always up to date.
        if settings.core.fixedLocation != nil || isInForeground && location != .unknown { return true }
        let location = await services.currentLocation(timeout: 4)
        guard location != .unknown else { return false }
        self.location = location
        updateLocation()
        return true
    }

    /// Returns what iOS shows about an aircraft around the user, or `nil` if there is no such aircraft.
    public func summary(of aircraft: AircraftAddress) async -> AircraftSummary? {
        await core.collection.load()
        let time = clock.now
        guard let scene = core.ownScene, let flight = scene.nearbyFlight(aircraft, at: time) else { return nil }
        return AircraftSummary(
            flight: flight,
            type: Atlas.bundled.aircraftType(flight.track.type),
            card: core.collection.contents.value?.cards[flight.track.type],
            isInView: scene[aircraft].map { scene.isInView($0, at: time) } ?? false,
            isFollowed: isFollowing(aircraft),
            sighting: latestSighting?.aircraft == aircraft ? latestSighting?.sighting : nil
        )
    }

    /// The aircraft around the user, the closest one first.
    public func nearbySummaries() async -> [AircraftSummary] {
        var summaries: [AircraftSummary] = []
        for flight in core.ownScene?.nearbyFlights(at: clock.now) ?? [] {
            if let summary = await summary(of: flight.id) { summaries.append(summary) }
        }
        return summaries
    }
}
