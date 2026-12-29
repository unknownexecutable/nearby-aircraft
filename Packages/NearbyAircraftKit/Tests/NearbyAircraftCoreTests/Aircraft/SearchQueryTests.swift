import Testing

@testable import NearbyAircraftCore

@Suite("Search query")
struct SearchQueryTests {
    @Test("finds the beginnings of words in any order")
    func matchesWords() {
        #expect(SearchQuery("los ang").matches("LOS ANGELES INTL"))
        #expect(SearchQuery("angeles los").matches("LOS ANGELES INTL"))
        #expect(!SearchQuery("gel").matches("LOS ANGELES INTL"))
        #expect(!SearchQuery("losangeles").matches("LOS ANGELES INTL"))
        #expect(!SearchQuery("").matches("LOS ANGELES INTL"))
    }

    @Test("ignores accents, punctuation and apostrophes")
    func ignoresPunctuation() {
        #expect(SearchQuery("Zürich").words == ["ZURICH"])
        #expect(SearchQuery("O'Hare, saint-denis").words == ["OHARE", "SAINT", "DENIS"])
        #expect(SearchQuery("  ,.- ").isEmpty)
    }

    @Test("recognizes texts that could be a callsign or a registration")
    func recognizesCodes() {
        #expect(SearchQuery("n-172 sp").code == "N172SP")
        #expect(SearchQuery("way too long for a code").code == nil)
        #expect(SearchQuery("").code == nil)
    }

    @Test("limits what a pasted text can cost")
    func limitsLength() {
        #expect(SearchQuery(String(repeating: "ab ", count: 500)).words.count == 8)
        #expect(SearchQuery(String(repeating: "x", count: 5000)).words.map(\.count) == [100])
    }
}
