import Foundation

/// Where an aircraft is in the sky for an observer at the center of a projection.
public struct SkyPosition: Sendable, Hashable {
    /// From -180 to 180.
    public let azimuth: Degrees
    /// The angle above the horizon.
    public let elevation: Degrees
    /// How long the sound of the aircraft is on its way.
    public let soundDelay: Seconds

    /// - Parameter observerAltitude: Above sea level, like the altitude of the aircraft.
    package init(of point: TrajectoryPoint, observerAltitude: Feet) {
        let height = max(0, (point.altitude.feet ?? 0) - observerAltitude) / feetPerNauticalMile
        azimuth = point.position.bearing
        elevation = atan2(height, point.position.distance) / radiansPerDegree
        // The speed of sound is about 660 knots.
        soundDelay = hypot(point.position.distance, height) * 5.45
    }
}
