public typealias Seconds = Double

/// A point in the time of the engine, which never jumps. Whatever is displayed or stored is a `Date` instead.
///
/// ``CoreClock`` converts between them.
public struct Timestamp: Sendable, Hashable, Comparable {
    public let seconds: Seconds

    public static let zero = Timestamp(seconds: 0)
    package static let distantPast = Timestamp(seconds: -.greatestFiniteMagnitude)

    package init(seconds: Seconds) { self.seconds = seconds }

    public static func < (left: Timestamp, right: Timestamp) -> Bool { left.seconds < right.seconds }
    public static func - (left: Timestamp, right: Timestamp) -> Seconds { left.seconds - right.seconds }
    package static func + (left: Timestamp, right: Seconds) -> Timestamp { Timestamp(seconds: left.seconds + right) }
    public static func - (left: Timestamp, right: Seconds) -> Timestamp { Timestamp(seconds: left.seconds - right) }
}
