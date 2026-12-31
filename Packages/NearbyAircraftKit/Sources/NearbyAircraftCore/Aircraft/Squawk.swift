/// A transponder code: four octal digits that a controller assigns to a flight.
public struct Squawk: RawRepresentable, Sendable, Hashable, Codable, CustomStringConvertible {
    public let rawValue: UInt16

    public static let emergency = Squawk(rawValue: 0o7700)
    public static let radioFailure = Squawk(rawValue: 0o7600)
    public static let hijacking = Squawk(rawValue: 0o7500)

    public init(rawValue: UInt16) { self.rawValue = rawValue & 0o7777 }

    /// Parses exactly four digits from 0 to 7.
    package init?(_ text: some StringProtocol) {
        guard text.utf8.count == 4, text.allSatisfy(\.isNumber), let value = UInt16(text, radix: 8) else { return nil }
        self.init(rawValue: value)
    }

    public var description: String {
        let digits = String(rawValue, radix: 8)
        return String(repeating: "0", count: 4 - digits.count) + digits
    }

    var isDistressSignal: Bool { [.emergency, .radioFailure, .hijacking].contains(self) }
}
