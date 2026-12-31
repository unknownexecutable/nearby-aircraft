/// Where an aircraft was at one moment of its flight.
public struct HistoryPoint: Sendable, Hashable {
    public let timestamp: Timestamp
    public let position: Coordinate
    public let altitude: Altitude
    public let groundSpeed: Knots
    public let heading: Degrees?
    let hasSatelliteNavigation: Bool?

    init(_ track: Track) {
        timestamp = track.timestamp
        position = track.position
        altitude = track.altitude
        groundSpeed = track.groundSpeed
        heading = track.heading
        hasSatelliteNavigation = track.hasSatelliteNavigation
    }
}
