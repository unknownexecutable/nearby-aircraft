/// Where an aircraft was at one moment of its flight.
public struct HistoryPoint: Sendable, Hashable {
    public let timestamp: Timestamp
    public let position: Coordinate
    public let altitude: Altitude
    public let groundSpeed: Knots

    init(_ track: Track) {
        timestamp = track.timestamp
        position = track.position
        altitude = track.altitude
        groundSpeed = track.groundSpeed
    }
}
