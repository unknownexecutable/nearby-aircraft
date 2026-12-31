import Foundation

/// When an aircraft is high enough above the horizon to be seen.
public struct UpcomingView: Sendable, Identifiable, CountdownEvent {
    public let track: Track
    /// In the past if the aircraft is already in view.
    public let time: Timestamp
    /// Where it appears, or where it is now.
    public let position: SkyPosition

    public var id: AircraftAddress { track.address }

    func isSameEvent(as other: UpcomingView) -> Bool { id == other.id }
}

extension UpcomingView {
    /// Looks up to 25 minutes ahead. Returns `nil` if the aircraft will most likely not come into view in this time.
    ///
    /// - Parameter destination: `nil` if it is unknown.
    init?(of track: Track, to destination: Atlas.Airport?, seenFrom observer: Coordinate, at time: Timestamp) {
        let altitude = Atlas.bundled.runways(around: observer, radius: 20).groundElevation
        let path = LongRangePath(of: track, at: time, to: destination, seenFrom: observer)
        guard let view = path?.firstView(observerAltitude: altitude) else { return nil }
        self.init(track: track, time: time + view.delay, position: view.position)
    }
}

extension SkyScene {
    /// Lower aircraft are behind trees and houses.
    package static let minimumElevation: Degrees = 10

    package func isInView(_ flight: Flight, at time: Timestamp) -> Bool {
        skyPosition(of: flight, at: time).map { $0.elevation >= Self.minimumElevation } ?? false
    }

    private func skyPosition(of flight: Flight, at time: Timestamp) -> SkyPosition? {
        guard let point = flight.trajectory.point(at: time), !point.altitude.isGround, point.altitude != .unknown else {
            return nil
        }
        return SkyPosition(of: point, observerAltitude: groundElevation)
    }

    /// Returns when the aircraft come into view, the next ones first.
    ///
    /// - Parameter isIncluded: Which aircraft are interesting.
    package func upcomingViews(after time: Timestamp, where isIncluded: (Track) -> Bool) -> [UpcomingView] {
        flights.filter { isIncluded($0.track) }.compactMap { flight -> UpcomingView? in
            for delay in stride(from: 0, through: timestamp + Self.validity - time, by: 5) {
                let time = time + delay
                guard let position = skyPosition(of: flight, at: time) else { return nil }
                if position.elevation >= Self.minimumElevation {
                    return UpcomingView(track: flight.track, time: time, position: position)
                }
            }
            return nil
        }.sorted { ($0.time, $0.id) < ($1.time, $1.id) }
    }
}

extension RouteService {
    /// Returns when an aircraft comes into view at a place, or `nil` if it will not within the next 25 minutes.
    func upcomingView(of track: Track, from place: Coordinate, at now: Timestamp) async -> UpcomingView? {
        // If the route is not available, the heading is all that is known.
        let route = try? await route(of: track.callsign)
        return UpcomingView(of: track, to: route?.currentLeg(of: track, at: now)?.destination, seenFrom: place, at: now)
    }
}
