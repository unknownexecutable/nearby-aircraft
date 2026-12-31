import Testing

@testable import NearbyAircraftPresentation

@Suite("Flags of countries")
struct CountryFlagTests {
    @Test("consist of the two letters of the code")
    func containLetters() {
        #expect(countryFlag("US") == "\u{1F1FA}\u{1F1F8}")
        #expect(countryFlag("DE") == "\u{1F1E9}\u{1F1EA}")
    }

    @Test("only exist for real codes", arguments: ["", "U", "us", "USA", "U1", "\u{C4}T"])
    func rejectOtherTexts(_ code: String) {
        #expect(countryFlag(code) == nil)
    }
}
