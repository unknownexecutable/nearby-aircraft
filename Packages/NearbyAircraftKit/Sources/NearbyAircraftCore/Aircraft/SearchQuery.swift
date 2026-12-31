import Foundation

/// A typed text, prepared for comparisons with names in capital letters.
package struct SearchQuery: Sendable {
    /// They consist of the letters A to Z and digits.
    package let words: [String]

    package init(_ text: String) {
        // Nobody types more than this, but a pasted text can have any length.
        let text = String(text.prefix(100))
        let ascii = text.applyingTransform(StringTransform("Latin-ASCII"), reverse: false) ?? text
        // An apostrophe does not separate words: `OHARE` finds `O'HARE`.
        words = ascii.uppercased().filter { !"'`´".contains($0) }
            .split { !$0.isASCII || !($0.isLetter || $0.isNumber) }.prefix(8).map(String.init)
    }

    var isEmpty: Bool { words.isEmpty }

    /// One or two letters are the beginning of thousands of names.
    var hasLongWord: Bool { words.contains { $0.count > 2 } }

    /// The text without spaces, if it is short enough to be a callsign, a registration or another code.
    var code: ShortCode? {
        let text = words.joined()
        return (1...ShortCode.capacity).contains(text.count) ? ShortCode(text) : nil
    }

    /// Whether every typed word is the beginning of a word of the name. Both `LOS ANG` and `ANGELES LOS` find `LOS ANGELES`.
    func matches(_ name: String) -> Bool {
        let nameWords = name.split { !($0.isLetter || $0.isNumber) }
        return !words.isEmpty && words.allSatisfy { word in nameWords.contains { $0.hasPrefix(word) } }
    }
}
