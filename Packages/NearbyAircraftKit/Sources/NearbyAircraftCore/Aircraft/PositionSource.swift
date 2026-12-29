/// How a position was determined.
package enum PositionSource: Sendable, Hashable {
    case unknown
    /// The aircraft sends its own position.
    case adsb
    /// ADS-B, relayed by a ground station on another frequency.
    case adsr
    /// Air traffic control radar, relayed by a ground station.
    case tisb
    /// The aircraft sends its own position via satellite, usually over an ocean.
    case adsc
    /// Calculated from the arrival times of a signal at several receivers. Off by up to some hundred feet.
    case mlat
    case other
}
