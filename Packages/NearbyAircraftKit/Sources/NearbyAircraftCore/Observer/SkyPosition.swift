import Foundation

/// Where an aircraft is in the sky for an observer at the center of a projection.
public struct SkyPosition: Sendable, Hashable {
    /// From -180 to 180.
    public let azimuth: Degrees
    /// The angle above the horizon.
    public let elevation: Degrees
    /// From the eye to the aircraft.
    public let slantRange: NauticalMiles
    /// How long the sound of the aircraft is on its way.
    public let soundDelay: Seconds

    /// - Parameter observerAltitude: Above sea level, like the altitude of the aircraft.
    package init(of point: TrajectoryPoint, observerAltitude: Feet) {
        self.init(of: point.position, point.altitude.feet ?? 0, observerAltitude: observerAltitude)
    }

    init(of position: LocalPoint, _ altitude: Feet, observerAltitude: Feet) {
        let altitude = max(observerAltitude, altitude)
        let height = altitude - observerAltitude
        let distance = position.distance
        azimuth = position.bearing
        elevation = atan2(height / feetPerNauticalMile, distance) / radiansPerDegree
        let speedOfSound = (ArrivingSound.speed(at: altitude) + ArrivingSound.speed(at: observerAltitude)) / 2
        slantRange = hypot(distance, height / feetPerNauticalMile)
        soundDelay = slantRange / speedOfSound * 3600
    }
}
