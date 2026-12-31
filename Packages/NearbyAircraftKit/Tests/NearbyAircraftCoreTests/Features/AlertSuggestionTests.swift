import Testing

@testable import NearbyAircraftCore

@Suite("Suggested alerts")
struct AlertSuggestionTests {
    @Test("are complete rules", arguments: AlertSuggestion.allCases)
    func areComplete(_ suggestion: AlertSuggestion) {
        #expect(suggestion.rule(named: "Name").isComplete)
        #expect(!suggestion.rule(named: "Name").filter.isEmpty)
    }

    @Test("only name giants that the app knows", arguments: AlertSuggestion.giantTypes)
    func nameKnownTypes(_ pattern: NamePattern) {
        #expect(Atlas.bundled.aircraftTypes.keys.contains(where: pattern.matches))
    }

    @Test("disappear as soon as the user has the rule, no matter how it is called")
    func disappear() {
        #expect(AlertSuggestion.missing(in: []) == AlertSuggestion.allCases)
        let rules = [AlertSuggestion.giants.rule(named: "Big ones")]
        #expect(AlertSuggestion.missing(in: rules) == [.emergencies, .military, .lowHelicopters])
        #expect(AlertSuggestion.missing(in: AlertSuggestion.allCases.map { $0.rule(named: "") }).isEmpty)
    }
}
