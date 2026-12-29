import Foundation
import NearbyAircraftCore

/// What a Live Activity shows about the followed flight.
public struct FlightActivityContent: Sendable, Hashable, Codable {
    public struct Landing: Sendable, Hashable, Codable {
        /// The airport and the runway, such as `SFO 28R`.
        public let runway: String
        public let date: Date
    }

    public let name: String
    /// Empty if unknown.
    public let type: String
    public let status: FollowedFlight.Status
    public let altitude: Altitude
    public let groundSpeed: Knots
    public let landing: Landing?

    /// Returns `nil` as long as the flight has not been found.
    init?(_ flight: FollowedFlight, clock: CoreClock) {
        guard let track = flight.track else { return nil }
        name = flight.name
        type = track.type.string
        status = flight.status
        altitude = track.altitude
        groundSpeed = track.groundSpeed
        landing = flight.landing.map { Landing(runway: $0.runway, date: clock.date(of: $0.time)) }
    }
}
