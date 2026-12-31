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
    /// The next one that is visible to the naked eye.
    public let spaceStationPass: SpaceStationPass?
    /// The nearest one within 400 miles.
    public let militaryAircraft: Track?
}
