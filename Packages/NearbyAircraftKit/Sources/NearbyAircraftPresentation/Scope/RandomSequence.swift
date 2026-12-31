/// Numbers that look random and are always the same, so that the picture does not change when it is drawn again.
struct RandomSequence {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    /// Returns a number from 0 to 1.
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        return Self.number(for: state)
    }

    /// Returns a number from 0 to 1 that depends only on two others.
    static func number(for first: UInt64, _ second: UInt64 = 0) -> Double {
        var value = first ^ (second &* 0x9E37_79B9_7F4A_7C15)
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((value ^ (value >> 31)) >> 11) / Double(1 << 53)
    }
}
