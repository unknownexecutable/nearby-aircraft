public enum Altitude: Sendable, Hashable, Codable {
    case unknown
    case ground
    case feet(Feet)

    public var feet: Feet? { if case .feet(let value) = self { value } else { nil } }

    public var isGround: Bool { self == .ground }
}
