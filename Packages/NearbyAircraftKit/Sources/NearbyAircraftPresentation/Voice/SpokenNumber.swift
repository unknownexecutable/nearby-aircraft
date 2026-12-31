import Foundation

/// The numbers in the names of aircraft types, as people say them.
enum SpokenNumber {
    private static let small = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    ]
    private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// In pairs from the end, such as `seven thirty-seven`, `two hundred` and `twelve zero seven`.
    static func text(_ digits: some StringProtocol) -> String {
        guard digits.count > 2, let tail = Int(digits.suffix(2)) else { return Int(digits).map(short) ?? "" }
        let head = text(digits.dropLast(2))
        if tail == 0 { return digits.hasSuffix("000") ? text(digits.dropLast(3)) + " thousand" : head + " hundred" }
        return head + " " + (tail < 10 ? "zero " : "") + short(tail)
    }

    /// From 0 to 99, such as `thirty-seven`.
    private static func short(_ number: Int) -> String {
        if number < 20 { return small[number] }
        return tens[number / 10] + (number.isMultiple(of: 10) ? "" : "-" + small[number % 10])
    }
}
