import NearbyAircraftPresentation
import Testing

@testable import NearbyAircraftCore

@Suite("Range of heights")
struct HeightRangeTests {
    private var filter = TrackFilter()

    @Test("consists of round numbers, which are closer to each other near the ground")
    mutating func roundNumbers() {
        filter.heights.move(.lowest, to: 0.0512, in: .aviation)
        filter.heights.move(.highest, to: 0.6032, in: .aviation)
        #expect(filter.minimumAltitude == 2000)
        #expect(filter.maximumAltitude == 24_000)
        #expect(filter.heights.position(of: .lowest) == 0.05)
        #expect(filter.heights.position(of: .highest) == 0.6)
    }

    @Test("is round in meters for those who use them")
    mutating func meters() throws {
        filter.heights.move(.highest, to: 0.1, in: .metric)
        let altitude = try #require(filter.maximumAltitude)
        #expect(abs(altitude * 0.3048 - 1200) < 0.01)
    }

    @Test("has no limit at the ends")
    mutating func ends() {
        filter.heights.move(.lowest, to: 0.3, in: .aviation)
        filter.heights.move(.highest, to: 0.7, in: .aviation)
        filter.heights.move(.lowest, to: -0.2, in: .aviation)
        filter.heights.move(.highest, to: 1.4, in: .aviation)
        #expect(filter.isEmpty)
    }

    @Test("cannot be turned upside down")
    mutating func order() {
        filter.heights.move(.lowest, to: 0.5, in: .aviation)
        filter.heights.move(.highest, to: 0.2, in: .aviation)
        #expect(filter.maximumAltitude == nil)
        filter.heights.move(.highest, to: 0.6, in: .aviation)
        filter.heights.move(.lowest, to: 0.9, in: .aviation)
        #expect(filter.minimumAltitude == 20_000)
    }

    @Test("moves the knob that is closer, or the one that can move if both are in the same place")
    mutating func findsLimit() {
        #expect(filter.heights.limit(closestTo: 0.4, isMovingUp: true) == .lowest)
        #expect(filter.heights.limit(closestTo: 0.6, isMovingUp: false) == .highest)
        filter.heights.move(.lowest, to: 1, in: .aviation)
        #expect(filter.heights.position(of: .lowest) == filter.heights.position(of: .highest))
        #expect(filter.heights.limit(closestTo: 1, isMovingUp: false) == .lowest)
        filter.heights.move(.lowest, to: 0, in: .aviation)
        filter.heights.move(.highest, to: 0, in: .aviation)
        #expect(filter.heights.limit(closestTo: 0, isMovingUp: true) == .highest)
    }

    @Test("can be changed step by step")
    mutating func steps() {
        filter.heights.move(.lowest, by: 3, in: .aviation)
        #expect(filter.minimumAltitude == 1500)
        filter.heights.move(.lowest, by: -3, in: .aviation)
        #expect(filter.minimumAltitude == nil)
        filter.heights.move(.highest, by: -1, in: .aviation)
        #expect(filter.maximumAltitude == 39_000)
        filter.heights.move(.highest, by: 1, in: .aviation)
        #expect(filter.maximumAltitude == nil)
        filter.heights.move(.highest, to: 0.25, in: .aviation)
        filter.heights.move(.highest, by: -1, in: .aviation)
        #expect(filter.maximumAltitude == 9500)
    }
}
