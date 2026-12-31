import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Records in the sky")
struct SkyRecordsTests {
    /// Returns a scene in which the aircraft have the numbers 1, 2 and so on.
    private func scene(_ aircraft: [(type: ShortCode, altitude: Feet, speed: Knots, year: String)]) -> SkyScene {
        let projection = LocalProjection(center: .sanFrancisco)
        let reports = aircraft.enumerated().map { index, aircraft in
            PositionReport.test(
                AircraftAddress(rawValue: UInt32(index + 1)),
                at: projection.coordinate(of: LocalPoint(x: Double(index + 2), y: 0))
            ) {
                ($0.type, $0.altitude, $0.groundSpeed) = (aircraft.type, .feet(aircraft.altitude), aircraft.speed)
                $0.details = AircraftDetails(model: "", owner: "", year: aircraft.year)
            }
        }
        let area = CoverageArea(center: .sanFrancisco, radius: 25)
        return SkyScene(of: TrackSnapshot(of: reports), in: area, at: .zero)
    }

    @Test("go to different aircraft")
    func findsRecords() throws {
        let scene = scene([
            ("B738", 34_000, 450, "2011"), ("A124", 30_000, 440, "1990"), ("C172", 3000, 100, "1967"),
            ("A320", 38_000, 430, ""), ("A320", 20_000, 400, ""),
        ])
        let records = SkyRecords(in: scene, at: .zero).records
        #expect(records.map(\.kind) == [.rarest, .oldest, .highest, .fastest])
        #expect(records.map(\.flight.id.rawValue) == [2, 3, 4, 1])
    }

    @Test("do not exist without traffic, and nobody is rare among common types")
    func needsTraffic() {
        #expect(SkyRecords(in: scene([]), at: .zero).records.isEmpty)
        #expect(SkyRecords(in: scene([("B738", 34_000, 450, "")]), at: .zero).records.map(\.kind) == [.highest])
    }
}
