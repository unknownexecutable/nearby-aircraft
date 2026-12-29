import Foundation

/// A list of codes or names with commas, such as `UAL, DLH`.
///
/// A text field applies it when the user has finished. While typing, a comma at the end has to remain.
public struct NameListFormat: ParseableFormatStyle {
    public struct Strategy: ParseStrategy {
        public func parse(_ text: String) -> [String] {
            text.split(separator: ",").map { $0.uppercased().filter { !$0.isWhitespace } }.filter { !$0.isEmpty }
        }
    }

    public var parseStrategy: Strategy { Strategy() }

    public func format(_ names: [String]) -> String { names.joined(separator: ", ") }
}

extension ParseableFormatStyle where Self == NameListFormat {
    public static var nameList: NameListFormat { NameListFormat() }
}
