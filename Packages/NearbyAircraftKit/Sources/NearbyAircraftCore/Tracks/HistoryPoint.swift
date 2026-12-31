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

extension [HistoryPoint] {
    /// Returns where the aircraft was closest to a moment.
    public func closest(to timestamp: Timestamp) -> HistoryPoint? {
        self.min { abs($0.timestamp - timestamp) < abs($1.timestamp - timestamp) }
    }
}
