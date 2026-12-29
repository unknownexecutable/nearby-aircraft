import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Nearby flights")
struct NearbyFlightTests {
    private func scene(_ reports: [PositionReport], around center: Coordinate) -> SkyScene {
        SkyScene(of: TrackSnapshot(of: reports), in: CoverageArea(center: center, radius: 25), at: .zero)
    }

    @Test("are the ones in the area, the closest one first")
    func areSorted() {
        let projection = LocalProjection(center: .sanFrancisco)
        let reports = [(1, 20.0), (2, 5), (3, 26)].map { number, distance in
            PositionReport.test(
                AircraftAddress(rawValue: number),
                at: projection.coordinate(of: LocalPoint(x: distance, y: 0))
            ) { $0.heading = 270 }
        }
        let scene = scene(reports, around: .sanFrancisco)
        #expect(scene.nearbyFlights(at: .zero).map(\.id.rawValue) == [2, 1])
        #expect(scene.nearbyFlight(AircraftAddress(rawValue: 3), at: .zero) == nil)
        // At 400 knots, the third one is in the area after 10 seconds.
        #expect(scene.nearbyFlight(AircraftAddress(rawValue: 3), at: Timestamp(seconds: 10)) != nil)
    }

    @Test("change places when one comes closer than another")
    func areSortedByCurrentDistance() {
        let projection = LocalProjection(center: .sanFrancisco)
        let reports = [-6.0, 5].enumerated().map { index, x in
            PositionReport.test(
                AircraftAddress(rawValue: UInt32(index + 1)),
                at: projection.coordinate(of: LocalPoint(x: x, y: 0))
            )
        }
        let scene = scene(reports, around: .sanFrancisco)
        #expect(scene.nearbyFlights(at: .zero).map(\.id.rawValue) == [2, 1])
        // Both fly east at 400 knots, one towards the user and one away.
        let later = scene.nearbyFlights(at: Timestamp(seconds: 36))
        #expect(later.map(\.id.rawValue) == [1, 2])
        #expect(abs(later[0].distance - 2) < 0.1)
        #expect(abs(later[0].skyPosition.azimuth + 90) < 1)
        // The first one is closer after 3 seconds, but the order remains for a while.
        #expect(scene.nearbyFlights(at: Timestamp(seconds: 9)).map(\.id.rawValue) == [2, 1])
        #expect(scene.nearbyFlights(at: Timestamp(seconds: 10)).map(\.id.rawValue) == [1, 2])
    }

    @Test("appear at an angle that depends on the elevation of the ground")
    func considerGroundElevation() throws {
        let denver = Coordinate(clampingLatitude: 39.86, longitude: -104.67)
        let position = LocalProjection(center: denver).coordinate(of: LocalPoint(x: 1, y: 0))
        let report = PositionReport.test(at: position) { $0.altitude = .feet(8000) }
        let flight = try #require(scene([report], around: denver).nearbyFlights(at: .zero).first)
        // The airport is about 5,400 feet above sea level.
        #expect(abs(flight.skyPosition.elevation - 23) < 1.5)
        #expect(abs(flight.skyPosition.azimuth - 90) < 1)
    }
}
