/// The 24-bit address of a transponder, assigned by the country of registration.
///
/// Ground stations also relay aircraft whose address they do not know, under one they have made up. Feeds mark these with
/// a `~`.
public struct AircraftAddress: Sendable, Hashable, Comparable {
    /// The address, with bit 24 set if a ground station has made it up.
    public let rawValue: UInt32

    package init(rawValue: UInt32) { self.rawValue = rawValue & 0x1FF_FFFF }

    /// Parses six hexadecimal digits, optionally preceded by a `~`.
    package init?(_ text: some StringProtocol) {
        let isSynthetic = text.first == "~"
        let digits = isSynthetic ? text.dropFirst() : text[...]
        guard digits.utf8.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else {
            return nil
        }
        rawValue = value | (isSynthetic ? 1 << 24 : 0)
    }

    var isSynthetic: Bool { rawValue >> 24 == 1 }

    /// Six hexadecimal digits in lowercase, without a `~`.
    public var digits: String {
        let text = String(rawValue & 0xFF_FFFF, radix: 16)
        return String(repeating: "0", count: 6 - text.count) + text
    }

    public static func < (left: AircraftAddress, right: AircraftAddress) -> Bool { left.rawValue < right.rawValue }
}

extension AircraftAddress: CustomStringConvertible, Codable {
    public var description: String { (isSynthetic ? "~" : "") + digits }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let address = AircraftAddress(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an aircraft address.")
        }
        self = address
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
