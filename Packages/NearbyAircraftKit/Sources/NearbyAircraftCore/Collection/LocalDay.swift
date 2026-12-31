import Foundation

/// A day of the calendar at the place of the user.
package struct LocalDay: Sendable, Hashable, Comparable, Strideable, Codable {
    /// Since January 1, 1970.
    package let number: Int

    package init(number: Int) { self.number = number }

    package init(_ date: Date, in timeZone: TimeZone) {
        let seconds = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        number = Int((seconds / 86_400).rounded(.down))
    }

    /// The number of the week, which begins on a Monday. January 5, 1970 was the first one.
    package var week: Int { Int((Double(number - 4) / 7).rounded(.down)) }

    /// How many days are left until the next Monday, including this one.
    package var remainingDaysInWeek: Int { (week + 1) * 7 + 4 - number }

    /// Returns noon on this day.
    package func noon(in timeZone: TimeZone) -> Date {
        let date = Date(timeIntervalSince1970: (Double(number) + 0.5) * 86_400)
        return date - Double(timeZone.secondsFromGMT(for: date))
    }

    package func advanced(by days: Int) -> LocalDay { LocalDay(number: number + days) }
    package func distance(to other: LocalDay) -> Int { other.number - number }
}
