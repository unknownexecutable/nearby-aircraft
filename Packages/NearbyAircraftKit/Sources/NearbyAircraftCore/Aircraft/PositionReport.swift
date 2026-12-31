/// What a feed says about an aircraft at one moment. Values that were missing or impossible are `nil` or empty.
package struct PositionReport: Sendable {
    package var address: AircraftAddress
    package var callsign = ShortCode.empty
    package var registration = ShortCode.empty
    /// The ICAO type code, such as `B738`.
    package var type = ShortCode.empty
    /// The ADS-B emitter category, such as `A3`.
    package var category = ShortCode.empty
    package var position: Coordinate
    /// The time of the position.
    package var timestamp: Timestamp
    package var source = PositionSource.unknown
    /// Whether the aircraft knows its position only within a mile or worse, as when the signal of the satellites is jammed.
    package var isNavigationDegraded = false
    /// The altitude above sea level, corrected for the local air pressure.
    package var altitude = Altitude.unknown
    /// The height above the ellipsoid of the satellites, which does not depend on the weather.
    package var geometricAltitude: Feet?
    package var verticalRate: FeetPerMinute = 0
    package var groundSpeed: Knots?
    /// The true heading over the ground.
    package var heading: Degrees?
    /// Positive to the right.
    package var rollAngle: Degrees?
    /// The altitude that is selected on the autopilot.
    package var selectedAltitude: Feet?
    /// The magnetic heading that is selected on the autopilot.
    package var selectedHeading: Degrees?
    package var squawk: Squawk?
    /// Where the wind at the aircraft comes from, and its speed. Only some aircraft reveal it.
    package var wind: (direction: Degrees, speed: Knots)?
    package var isMilitary = false
    package var details: AircraftDetails?

    package init(address: AircraftAddress, position: Coordinate, timestamp: Timestamp) {
        self.address = address
        self.position = position
        self.timestamp = timestamp
    }
}
