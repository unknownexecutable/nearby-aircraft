import Foundation
import NearbyAircraftCore

/// What a Live Activity shows about the followed flight.
public struct FlightActivityContent: Sendable, Hashable, Codable {
    public struct Landing: Sendable, Hashable, Codable {
        /// The airport and the runway, such as `SFO 28R`.
        public let runway: String
        public let date: Date
    }

    /// When the aircraft comes into view of the user, and where they have to look.
    public struct Appearance: Sendable, Hashable, Codable {
        public let date: Date
        public let azimuth: Degrees
    }

    public let name: String
    /// Empty if unknown.
    public let type: String
    public let status: FollowedFlight.Status
    public let altitude: Altitude
    public let groundSpeed: Knots
    public let landing: Landing?
    /// `nil` if it is in view already, or if it will not come into view soon.
    public let appearance: Appearance?

    /// When something happens next.
    public func nextDate(after date: Date) -> Date? {
        [appearance?.date, landing?.date].compactMap(\.self).filter { $0 > date }.min()
    }

    /// Returns `nil` as long as the flight has not been found.
    init?(_ flight: FollowedFlight, _ view: UpcomingView?, _ clock: CoreClock) {
        guard let track = flight.track else { return nil }
        name = flight.name
        type = track.type.string
        status = flight.status
        altitude = track.altitude
        groundSpeed = track.groundSpeed
        landing = flight.landing.map { Landing(runway: $0.runway, date: clock.date(of: $0.time)) }
        appearance = view.map { Appearance(date: clock.date(of: $0.time), azimuth: $0.position.azimuth) }
    }
}
