import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Sky scene")
struct SkySceneTests {
    private let area = CoverageArea(center: Coordinate(clampingLatitude: 37.6, longitude: -122.4), radius: 25)

    /// An aircraft 6 miles south of the center that flies north at 300 knots.
    private func northbound(at latitude: Degrees = 37.5, after elapsed: Seconds = 0) -> PositionReport {
        .test(at: Coordinate(clampingLatitude: latitude, longitude: -122.4), after: elapsed) {
            $0.callsign = "UAL1"
            $0.groundSpeed = 300
            $0.heading = 0
        }
    }

    @Test("contains the aircraft that are or will be in the area, the ones that come closest first")
    func sortsFlights() {
        let approaching = AircraftAddress(rawValue: 0xA00002)
        let leaving = AircraftAddress(rawValue: 0xA00003)
        let parked = AircraftAddress(rawValue: 0xA00004)
        let snapshot = TrackSnapshot(
            of: [
                // 48 miles away at 400 knots.
                .test(approaching, at: Coordinate(clampingLatitude: 37.55, longitude: -123.4)),
                .test(leaving, at: Coordinate(clampingLatitude: 37.6, longitude: -121.8)),
                .test(parked, at: area.center) { $0.altitude = .ground },
                northbound(),
            ]
        )
        #expect(SkyScene(of: snapshot, in: area, at: .zero).flights.map(\.id) == [.test, approaching])
        let scene = SkyScene(of: snapshot, in: area, at: .zero, includesGroundTraffic: true)
        #expect(scene.flights.map(\.id) == [.test, approaching, parked])
    }

    @Test("tells when the last aircraft was received if that is minutes ago")
    func reportsOutdatedReception() {
        let other = PositionReport.test(AircraftAddress(rawValue: 2), at: area.center, after: -100)
        let scene = SkyScene(of: TrackSnapshot(of: [other, northbound()]), in: area, at: .zero)
        #expect(scene.flights.count == 2)
        #expect(scene.outdatedReception(at: Timestamp(seconds: 60)) == nil)
        #expect(scene.outdatedReception(at: Timestamp(seconds: 120)) == .zero)
        let emptyScene = SkyScene(of: TrackSnapshot(of: []), in: area, at: .zero)
        #expect(emptyScene.outdatedReception(at: Timestamp(seconds: 600)) == nil)
    }

    @Test("predicts where the aircraft fly")
    func predictsFlights() throws {
        let scene = SkyScene(of: TrackSnapshot(of: [northbound()]), in: area, at: .zero)
        let flight = try #require(scene[.test])
        #expect(try #require(flight.trajectory.point(at: Timestamp(seconds: 36))).position.y > -3.1)
        #expect(flight.closestDistance < 0.2)
        let pass = try #require(scene.overheadPasses.first)
        #expect(abs(pass.time.seconds - 72) < 1, "6 miles at 300 knots")
    }

    @Test(
        "announces the landings that followed in real traffic",
        arguments: [
            // The times are those of the first position on the ground, which can be received a minute after the threshold.
            (
                "los-angeles", Coordinate(clampingLatitude: 33.94, longitude: -118.40),
                [
                    ("LAX 25L", 69), ("LGB 30", 99), ("LAX 24R", 121), ("SNA 2L", 177), ("LAX 24R", 210),
                    ("VNY 16R", 194), ("LGB 30", 215),
                ]
            ),
            (
                "london", Coordinate(clampingLatitude: 51.47, longitude: -0.45),
                [("LTN 25", 32), ("LHR 27L", 98), ("LGW 26L", 137), ("LHR 27L", 190), ("LHR 27L", 272)]
            ),
        ] as [(String, Coordinate, [(runway: String, time: Seconds)])]
    )
    func predictsRealLandings(place: String, center: Coordinate, landings: [(runway: String, time: Seconds)]) throws {
        let area = CoverageArea(center: center, radius: 40)
        let reports = try TestFiles.recordedTraffic(place).reports(at: .zero, around: area)
        let predictions = SkyScene(of: TrackSnapshot(of: reports), in: area, at: .zero).landings.filter {
            $0.time.seconds < 240
        }
        #expect(predictions.map(\.runway) == landings.map(\.runway))
        for (prediction, landing) in zip(predictions, landings) {
            #expect((5...55).contains(landing.time - prediction.time.seconds), "\(landing)")
        }
    }

    @Test("announces a pass only if the aircraft is high above the ground, not just above the sea")
    func considersGroundElevation() throws {
        // 2 miles west of the center, 9,000 feet above the sea.
        func passCount(near code: ShortCode) throws -> Int {
            let center = try #require(Atlas.bundled.airport(code)).coordinate
            let start = LocalProjection(center: center).coordinate(of: LocalPoint(x: -2, y: -6))
            let report = PositionReport.test(at: start) {
                ($0.heading, $0.groundSpeed, $0.altitude) = (0, 300, .feet(9000))
            }
            let area = CoverageArea(center: center, radius: 25)
            return SkyScene(of: TrackSnapshot(of: [report]), in: area, at: .zero).overheadPasses.count
        }
        #expect(try passCount(near: "SFO") == 1)
        #expect(try passCount(near: "DEN") == 0)
    }

    @Test("continues where the previous scene shows the aircraft, and corrects the error within seconds")
    func continuesPreviousScene() throws {
        let first = SkyScene(of: TrackSnapshot(of: [northbound()]), in: area, at: .zero)
        // After 12 seconds it should have flown one mile, but it has flown two. The user has moved as well.
        let time = Timestamp(seconds: 12)
        let snapshot = TrackSnapshot(of: [northbound(at: 37.5 + 2 / 60, after: 12)])
        let center = Coordinate(clampingLatitude: 37.605, longitude: -122.4)
        let second = SkyScene(of: snapshot, in: CoverageArea(center: center, radius: 25), at: time, previous: first)

        let trajectory = try #require(second[.test]).trajectory
        let predictedDistance = 6.3 - 1
        #expect(abs(trajectory.points[0].position.y + predictedDistance) < 0.01)
        let later = try #require(trajectory.point(at: time + 24))
        let actualDistance = 6.3 - 2 - 2
        #expect(abs(later.position.y + actualDistance) < 0.01)
    }

    @Test("shows the same flight as before as long as there is no new report")
    func keepsPrediction() throws {
        var report = northbound(at: 37.2)
        (report.verticalRate, report.selectedAltitude) = (2000, 6000)
        let snapshot = TrackSnapshot(of: [report])
        let time = Timestamp(seconds: 31)
        let first = SkyScene(of: snapshot, in: area, at: .zero)
        let second = SkyScene(of: snapshot, in: area, at: time, previous: first)
        for elapsed in [0, 10, 60, 120] as [Seconds] {
            let before = try #require(first[.test]?.trajectory.point(at: time + elapsed))
            let after = try #require(second[.test]?.trajectory.point(at: time + elapsed))
            #expect(hypot(before.position.x - after.position.x, before.position.y - after.position.y) < 0.01)
            #expect(abs(try #require(before.altitude.feet) - #require(after.altitude.feet)) < 5, "after \(elapsed) s")
        }
    }

    @Test("does not show an aircraft behind the runway if nobody has received its landing", arguments: [5, 60, 200])
    func leavesOutLandedAircraft(age: Seconds) throws {
        let aircraft = try SimulatedAircraft.approaching("SFO 28R", callsign: "UAL1")
        // 200 feet above the ground, half a mile before the threshold.
        let start = Date(timeIntervalSince1970: 1_798_315_200)
        let position = SimulatedSky(aircraft: [aircraft]).positions(at: start + 204)[0]
        let snapshot = TrackSnapshot(of: [position.report(timestamp: .zero)])
        let area = CoverageArea(center: .sanFrancisco, radius: 25)
        let scene = SkyScene(of: snapshot, in: area, at: Timestamp(seconds: age))
        #expect(scene.landings.map(\.runway) == (age == 5 ? ["SFO 28R"] : []))
        #expect(scene.flights.count == (age == 5 ? 1 : 0))
    }

    @Test("has the runways of its own area, also after a scene of another one")
    func loadsRunways() {
        func scene(around center: Coordinate, previous: SkyScene?) -> SkyScene {
            let area = CoverageArea(center: center, radius: 20)
            return SkyScene(of: .empty, in: area, at: .zero, previous: previous)
        }
        let sanFrancisco = scene(around: .sanFrancisco, previous: nil)
        #expect(sanFrancisco.runwaySet.runways.contains { $0.name == "SFO 28R" })
        #expect(
            scene(around: .sanFrancisco, previous: sanFrancisco).runwaySet.runways == sanFrancisco.runwaySet.runways
        )
        let denver = scene(around: Coordinate(clampingLatitude: 39.8, longitude: -104.7), previous: sanFrancisco)
        #expect(denver.runwaySet.runways.contains { $0.name == "DEN 16R" })
        #expect(denver.projection.center == denver.area.center)
    }

    @Test("moves an aircraft at once if it is far from where the previous scene shows it")
    func jumps() throws {
        let first = SkyScene(of: TrackSnapshot(of: [northbound()]), in: area, at: .zero)
        let snapshot = TrackSnapshot(of: [northbound(at: 37.8, after: 1)])
        let second = SkyScene(of: snapshot, in: area, at: Timestamp(seconds: 1), previous: first)
        #expect(abs(try #require(second[.test]).trajectory.points[0].position.y - 12) < 0.01)
    }
}

@Suite("Magnetic variation")
struct MagneticVariationTests {
    /// Returns tracks whose autopilots are set to the heading they fly, as a compass shows it.
    private func tracks(count: Int, variation: Degrees) -> [Track] {
        (0..<count).map { index in
            Track(
                .test {
                    $0.heading = Double(index) * 37
                    $0.selectedHeading = compassDegrees(Double(index) * 37 - variation + Double(index % 3) - 1)
                }
            )
        }
    }

    @Test("is the usual difference between the true and the magnetic heading")
    func estimatesVariation() throws {
        let turning = (0..<4).map { _ in Track(.test { $0.selectedHeading = 200 }) }
        let variation = try #require((tracks(count: 12, variation: 13) + turning).magneticVariation)
        #expect(abs(variation - 13) <= 1)
    }

    @Test("is unknown if fewer than five aircraft agree")
    func requiresAgreement() {
        #expect(tracks(count: 4, variation: 13).magneticVariation == nil)
        #expect([Track]().magneticVariation == nil)
    }
}
