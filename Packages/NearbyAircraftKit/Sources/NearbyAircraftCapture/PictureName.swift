import Foundation

/// The name of a file with a picture. It begins with the date at which the user has taken it.
public struct PictureName: Sendable, Hashable {
    public let text: String

    public init(takenAt date: Date) {
        let seconds = date.timeIntervalSince1970.formatted(
            .number.precision(.fractionLength(3)).grouping(.never).locale(Locale(identifier: "en_US_POSIX"))
        )
        text = "\(seconds) \(UUID().uuidString)"
    }

    /// Returns `nil` if the text does not begin with a date.
    public init?(_ text: String) {
        guard Self.date(in: text) != nil else { return nil }
        self.text = text
    }

    /// Exact to a millisecond.
    public var date: Date { Self.date(in: text) ?? .distantPast }

    private static func date(in text: String) -> Date? {
        guard let seconds = text.split(separator: " ").first.flatMap({ Double($0) }), seconds.isFinite else {
            return nil
        }
        return Date(timeIntervalSince1970: seconds)
    }
}
