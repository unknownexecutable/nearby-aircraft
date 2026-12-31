/// Returns the flag of a country as a character.
/// - Parameter code: The two-letter ISO code.
public func countryFlag(_ code: String) -> String? {
    let letters = code.unicodeScalars
    guard letters.count == 2, letters.allSatisfy({ ("A"..."Z").contains($0) }) else { return nil }
    // Two regional indicators in a row are a flag. The one for A has the number 0x1F1E6.
    let indicators = letters.compactMap { Unicode.Scalar($0.value - 65 + 0x1F1E6) }
    return String(String.UnicodeScalarView(indicators))
}
