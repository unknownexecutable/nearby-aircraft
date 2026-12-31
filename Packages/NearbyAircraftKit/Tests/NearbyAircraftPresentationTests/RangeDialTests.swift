import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Dial of the range", .onSimulatedPhone)
struct RangeDialTests {
    @Test("counts and draws what is within the range, and stays inside of its frame")
    func showsRange() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(20)
            let flights = try #require(phone.app.ownScene).nearbyFlights(at: phone.app.clock.now)
            let dial = RangeDial(flights, closest: phone.app.closestAircraft)
            let counts = AppSettings.radii.map { dial.count(within: Double($0)) }
            #expect(counts == counts.sorted())
            #expect(try #require(counts.last) > 0)
            #expect(
                dial.drawing(range: 100).shapes.count > RangeDial([], closest: nil).drawing(range: 100).shapes.count
            )
            // Also while the dial moves.
            for range in [5, 7.3, 25, 61, 100] {
                let points = dial.drawing(range: range).shapes.flatMap(\.elements).flatMap(\.points)
                let frame = CGRect(origin: .zero, size: RangeDial.size)
                #expect(points.allSatisfy(frame.contains))
            }
            try await phone.expectOrderlyExit()
        }
    }

    @Test("has a picture for each suggested alert except for emergencies", arguments: AlertSuggestion.allCases)
    func knowsExamples(_ suggestion: AlertSuggestion) {
        let type = suggestion.rule(named: "").exampleType
        #expect((type == nil) == (suggestion == .emergencies))
        if let type { #expect(AircraftSymbol(of: type, heading: 0, in: .ink) != nil) }
    }
}
