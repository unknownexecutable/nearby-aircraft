import Foundation

/// Everything that the transponder of an aircraft sends. A value that was not sent is `nil`.
///
/// It is only decoded for queries about a single aircraft.
public struct InstrumentReadings: Sendable, Hashable {
    /// The raw values are the names in the readsb format.
    public enum AutopilotMode: String, Sendable, Hashable, CaseIterable {
        case autopilot
        case verticalNavigation = "vnav"
        case altitudeHold = "althold"
        case approach
        case lateralNavigation = "lnav"
        case collisionAvoidance = "tcas"
    }

    /// The raw values are the names in the readsb format.
    public enum Emergency: String, Sendable, Hashable, CaseIterable {
        case general
        case medical = "lifeguard"
        case minimumFuel = "minfuel"
        case radioFailure = "nordo"
        case unlawfulInterference = "unlawful"
        case downedAircraft = "downed"
    }

    public var indicatedAirspeed: Knots?
    public var trueAirspeed: Knots?
    public var mach: Double?
    /// Positive to the right.
    public var rollAngle: Degrees?
    /// Degrees per second, positive to the right.
    public var turnRate: Double?
    /// The direction of the nose. In a crosswind it differs from the direction of flight.
    public var trueHeading: Degrees?
    public var magneticHeading: Degrees?

    /// The direction that the wind comes from.
    public var windDirection: Degrees?
    public var windSpeed: Knots?
    /// Degrees Celsius.
    public var outsideAirTemperature: Double?

    /// The altitude for a standard pressure of 1013.25 hPa.
    public var pressureAltitude: Feet?
    /// The altitude from satellite navigation.
    public var geometricAltitude: Feet?
    public var barometricRate: FeetPerMinute?
    public var geometricRate: FeetPerMinute?

    public var selectedAltitude: Feet?
    /// The next altitude in the flight plan.
    public var plannedAltitude: Feet?
    /// Magnetic.
    public var selectedHeading: Degrees?
    /// The pressure that is set on the altimeters, in hPa.
    public var altimeterSetting: Double?
    public var autopilotModes: Set<AutopilotMode> = []
    /// What the crew has declared.
    public var emergency: Emergency?

    /// The radius within which the true position is guaranteed to be.
    public var containmentRadius: Feet?
    /// The accuracy category of the position (NACp), from 0 to 11.
    public var positionAccuracy: Int?
    /// The probability category that the containment radius is exceeded (SIL), from 0 to 3.
    public var sourceIntegrityLevel: Int?
    public var adsbVersion: Int?
    /// The average signal strength at the receivers in dBFS.
    public var signalStrength: Double?
    public var messageCount: Int?

    /// The component of the wind in the direction of flight. A headwind is negative.
    public func tailwind(on heading: Degrees?) -> Knots? {
        guard let windDirection, let windSpeed, let heading else { return nil }
        return UpperAir.Wind(direction: windDirection, speed: windSpeed, isMeasured: true).tailwind(on: heading)
    }
}
