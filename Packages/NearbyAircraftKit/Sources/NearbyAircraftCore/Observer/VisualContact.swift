import Foundation

/// Whether the user can see an aircraft, and how large it is.
public struct VisualContact: Sendable, Hashable {
    public enum Obstacle: Sendable, Hashable {
        /// The aircraft is so low that houses and trees are in the way.
        case horizon
        case clouds
        case haze
        /// The aircraft is too small for the eye.
        case distance
    }

    /// `nil` if the user can see the aircraft.
    public let obstacle: Obstacle?
    /// The wingspan, compared with the diameter of the moon.
    public let size: Double
    /// Whether only the lights of the aircraft are visible.
    public let isDark: Bool
    /// `false` if there can be clouds in the way that nobody has reported.
    public let isWeatherKnown: Bool

    /// - Parameters:
    ///   - location: Where the observer is.
    package init(
        of track: Track,
        at position: SkyPosition,
        _ altitude: Altitude,
        from location: Coordinate,
        on date: Date,
        in sky: SkyConditions?
    ) {
        self.init(
            of: track.airframe,
            slantRange: position.slantRange,
            elevation: position.elevation,
            altitude: altitude.feet ?? 0,
            in: sky,
            // Half an hour after sunset, the sky is too dark to see an aircraft without its lights.
            isDark: CelestialBody.sun.position(from: location, at: date).elevation < -6
        )
    }

    init(
        of airframe: Airframe,
        slantRange: NauticalMiles,
        elevation: Degrees,
        altitude: Feet,
        in sky: SkyConditions?,
        isDark: Bool
    ) {
        let angle = atan2(airframe.wingspan / feetPerNauticalMile, slantRange) / radiansPerDegree
        size = angle / (2 * CelestialBody.angularRadius)
        self.isDark = isDark
        isWeatherKnown = sky?.isWeatherKnown ?? false
        obstacle =
            if elevation < SkyScene.minimumElevation {
                .horizon
            } else if altitude > sky?.cloudBase ?? .infinity {
                .clouds
            } else if slantRange > sky?.visibility ?? .infinity {
                .haze
            } else if isDark ? slantRange > 25 : angle < 0.06 {
                // The eye needs about one arc minute, and the fuselage is much thinner than the wings are long. This is 6 miles for
                // a light aircraft and 18 for a Boeing 737. The lights have to be visible from far away.
                .distance
            } else {
                nil
            }
    }
}
