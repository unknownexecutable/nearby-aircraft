import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Units")
struct UnitSystemTests {
    @Test("are converted correctly")
    func convert() {
        #expect(UnitSystem.aviation.length(1000).value == 1000)
        #expect(abs(UnitSystem.metric.length(1000).value - 304.8) < 1e-9)
        #expect(abs(UnitSystem.metric.distance(1).value - 1.852) < 1e-9)
        #expect(abs(UnitSystem.imperial.distance(1).value - 1.15078) < 1e-4)
        #expect(abs(UnitSystem.metric.speed(100).value - 185.2) < 0.01)
        #expect(abs(UnitSystem.imperial.speed(100).value - 115.078) < 0.01)
        #expect(UnitSystem.imperial.verticalRate(500).value == 500)
        #expect(abs(UnitSystem.metric.verticalRate(1000).value - 5.08) < 1e-9)
        #expect(UnitSystem.aviation.temperature(celsius: 20).value == 20)
        #expect(abs(UnitSystem.imperial.temperature(celsius: 20).value - 68) < 1e-9)
        #expect(abs(UnitSystem.imperial.pressure(hectopascals: 1013.25).value - 29.92) < 0.01)
        #expect(abs(UnitSystem.metric.visibility(miles: 10).value - 16.09) < 0.01)
    }

    @Test("apply to the numbers that the user types", arguments: UnitSystem.allCases)
    func convertTypedNumbers(units: UnitSystem) throws {
        var number: Double?
        number[feetIn: units] = 3000
        #expect(abs(try #require(number) - (units == .metric ? 9842.52 : 3000)) < 0.01)
        #expect(abs(try #require(number[feetIn: units]) - 3000) < 1e-9)
        number[knotsIn: units] = 500
        #expect(abs(try #require(number) - [.aviation: 500, .metric: 269.98, .imperial: 434.49][units]!) < 0.02)
        #expect(abs(try #require(number[knotsIn: units]) - 500) < 1e-9)
        number[nauticalMilesIn: units] = 10
        #expect(abs(try #require(number) - [.aviation: 10, .metric: 5.4, .imperial: 8.69][units]!) < 0.01)
        #expect(abs(try #require(number[nauticalMilesIn: units]) - 10) < 1e-9)
        number[nauticalMilesIn: units] = nil
        #expect(number == nil)
    }
}
