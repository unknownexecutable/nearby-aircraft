/// Where the user is when they do not want to be disturbed by aircraft.
public enum ListeningPlace: String, Sendable, Codable, CaseIterable {
    case outdoors
    case openWindow
    case closedWindow

    /// The level outside from which on an aircraft can be heard, in dB(A).
    ///
    /// An open window takes away about 15 dB and a closed one 25 dB.
    public var audibleLevel: Double {
        switch self {
        case .outdoors: 40
        case .openWindow: 55
        case .closedWindow: 65
        }
    }
}
