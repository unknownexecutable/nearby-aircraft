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
        /// Above the horizon.
        public let elevation: Degrees
    }

    public let name: String
    /// Empty if unknown.
    public let type: ShortCode
    public let status: FollowedFlight.Status
    public let altitude: Altitude
    public let groundSpeed: Knots
    let heading: Degrees?
    public let landing: Landing?
    /// `nil` if it is in view already, or if it will not come into view soon.
    public let appearance: Appearance?

    /// When something happens next.
    public func nextDate(after date: Date) -> Date? {
        [appearance?.date, landing?.date].compactMap(\.self).filter { $0 > date }.min()
    }

    /// The aircraft as a small symbol, in the color of its height.
    public var symbol: AircraftSymbol? { AircraftSymbol(of: type, heading: heading, in: .height(altitude)) }

    /// The place in the sky where the aircraft comes into view, or else the aircraft itself.
    public var picture: (drawing: LineDrawing, size: CGSize)? {
        let aircraft = Atlas.bundled.aircraftType(type)
        if let appearance {
            let dome = SkyDome(
                with: aircraft,
                azimuth: appearance.azimuth,
                elevation: appearance.elevation,
                heading: heading,
                in: .height(altitude)
            )
            return (dome.drawing, SkyDome.size)
        }
        return aircraft.map { (AircraftPortrait(of: $0, at: altitude).drawing, AircraftPortrait.size) }
    }

    /// Returns `nil` as long as the flight has not been found.
    init?(_ flight: FollowedFlight, _ view: UpcomingView?, _ clock: CoreClock) {
        guard let track = flight.track else { return nil }
        name = flight.name
        type = track.type
        status = flight.status
        altitude = track.altitude
        groundSpeed = track.groundSpeed
        heading = track.heading
        landing = flight.landing.map { Landing(runway: $0.runway, date: clock.date(of: $0.time)) }
        appearance = view.map { view in
            Appearance(
                date: clock.date(of: view.time),
                azimuth: view.position.azimuth,
                elevation: view.position.elevation
            )
        }
    }
}
