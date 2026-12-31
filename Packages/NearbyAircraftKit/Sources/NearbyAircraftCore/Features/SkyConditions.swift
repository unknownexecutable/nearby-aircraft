/// What the user can see in the sky besides the aircraft nearby.
public struct SkyConditions: Sendable {
    public let location: Coordinate
    /// Whether a weather station nearby has reported the clouds and the visibility.
    let isWeatherKnown: Bool
    /// The altitude above sea level of the clouds that hide the aircraft above them. `nil` if there are none or if the weather is
    /// unknown.
    public let cloudBase: Feet?
    /// How far one can see. `nil` if it is unknown, or farther than the weather station measures.
    let visibility: NauticalMiles?
    /// The nearest one within 400 miles.
    public let militaryAircraft: Track?

    /// Whether there is nothing to tell the user, for example because the sky is clear.
    public var isEmpty: Bool { cloudBase == nil && militaryAircraft == nil }
}
