/// How much data the engine may use for traffic that is only nice to have.
public enum DataUsage: Sendable {
    /// On Wi-Fi.
    case unrestricted
    /// On a cellular network or a personal hotspot.
    case reduced
    /// In Low Data Mode.
    case minimal

    /// The number of areas into which the map of a large region is divided.
    var maximumAreaCount: Int {
        switch self {
        case .unrestricted: 24
        case .reduced: 12
        case .minimal: 4
        }
    }

    /// The factor by which the time between two queries of the same area is extended.
    var intervalFactor: Double {
        switch self {
        case .unrestricted: 1
        case .reduced: 1.6
        case .minimal: 4
        }
    }
}
