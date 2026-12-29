/// Up to eight characters from `A` to `Z`, `0` to `9`, `_`, `-`, `+` and `.`, such as a callsign, a registration or a type code.
///
/// A short `String` needs no allocation either, but takes twice the space and is much slower to compare and to hash. This
/// matters when thousands of aircraft are updated and searched.
public struct ShortCode: Sendable, Hashable, Comparable {
    /// ASCII characters, the first one in the highest byte. Unused bytes are 0.
    let bits: UInt64

    static let capacity = 8
    package static let empty = ShortCode(bits: 0)

    init(bits: UInt64) { self.bits = bits }

    /// Converts letters to uppercase, and leaves out unsupported characters and everything after the eighth one.
    package init(_ text: some StringProtocol) { self.init(utf8: text.utf8) }

    package init(utf8 bytes: some Sequence<UInt8>) {
        var bits: UInt64 = 0
        var shift = 56
        for byte in bytes where shift >= 0 {
            let character: UInt8
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "_"),
                UInt8(ascii: "-"), UInt8(ascii: "+"), UInt8(ascii: "."):
                character = byte
            case UInt8(ascii: "a")...UInt8(ascii: "z"): character = byte - 0x20
            default: continue
            }
            bits |= UInt64(character) << shift
            shift -= 8
        }
        self.bits = bits
    }

    // MARK: Characters

    public var isEmpty: Bool { bits == 0 }

    var count: Int { 8 - bits.trailingZeroBitCount / 8 }

    /// The ASCII character at an index, or 0 after the end.
    subscript(index: Int) -> UInt8 { UInt8(truncatingIfNeeded: bits >> (56 - 8 * index)) }

    func isDigit(at index: Int) -> Bool { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(self[index]) }

    func isLetter(at index: Int) -> Bool { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(self[index]) }

    public var string: String { String(decoding: (0..<count).map { self[$0] }, as: UTF8.self) }

    // MARK: Parts

    // Swift's `<<` and `>>` yield 0 if all bits are shifted out.

    func hasPrefix(_ other: ShortCode) -> Bool { prefix(other.count) == other }

    func prefix(_ length: Int) -> ShortCode { ShortCode(bits: bits & ~(UInt64.max >> (8 * length))) }

    func dropFirst(_ length: Int) -> ShortCode { ShortCode(bits: bits << (8 * length)) }

    public static func < (left: ShortCode, right: ShortCode) -> Bool { left.bits < right.bits }
}

extension ShortCode: CustomStringConvertible, ExpressibleByStringLiteral, Codable {
    public var description: String { string }

    public init(stringLiteral value: String) { self.init(value) }

    public init(from decoder: any Decoder) throws { self.init(try decoder.singleValueContainer().decode(String.self)) }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}
