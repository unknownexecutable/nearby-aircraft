import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// Compares predictions with what aircraft really did.
///
/// The recording contains 1,150 random moments from a day in the archive of adsb.lol, each of another aircraft.
@Suite("Recorded flights")
struct RecordedFlightTests {
    private struct Recording: Decodable {
        let flights: [RecordedFlight]

        static func load() throws -> Recording {
            try JSONDecoder().decode(Recording.self, from: TestFiles.data("Fixtures/recorded-flights.json"))
        }
    }

    private struct RecordedFlight: Decodable {
        struct Landing: Decodable {
            /// Of the first position on the ground.
            let time: Seconds
            let runway: String
        }

        /// Such as `climbing`.
        let situation: String
        let type: ShortCode
        let category: ShortCode
        /// Time, latitude, longitude, altitude, speed, heading and vertical rate. The last report is from the start.
        let reports: [[Double]]
        let selectedAltitude: Feet?
        /// True.
        let selectedHeading: Degrees?
        /// Time, latitude and longitude after the start.
        let positions: [[Double]]
        let landing: Landing?

        func track() throws -> Track {
            let reports = reports.map { values in
                let position = Coordinate(clampingLatitude: values[1], longitude: values[2])
                return PositionReport.test(at: position, after: values[0]) { report in
                    (report.type, report.category) = (type, category)
                    (report.altitude, report.groundSpeed) = (.feet(values[3]), values[4])
                    (report.heading, report.verticalRate) = (values[5], values[6])
                    (report.selectedAltitude, report.selectedHeading) = (selectedAltitude, selectedHeading)
                }
            }
            var aircraft = TrackedAircraft(try #require(reports.first), from: .adsbLol, revision: 0)
            for report in reports.dropFirst() { aircraft.merge(report, from: .adsbLol, revision: 0) }
            return aircraft.track
        }

        func position(after elapsed: Seconds) throws -> Coordinate {
            let values = try #require(positions.first { $0[0] == elapsed })
            return Coordinate(clampingLatitude: values[1], longitude: values[2])
        }
    }

    private func prediction(of track: Track) throws -> (trajectory: Trajectory, projection: LocalProjection) {
        let runways = Atlas.bundled.runways(around: track.position, radius: 46)
        // The selected headings in the recording are already corrected.
        let trajectory = track.trajectory(from: .zero, among: runways, magneticVariation: 0)
        return (try #require(trajectory), runways.projection)
    }

    @Test(
        "are close to their predictions after half a minute, much closer than to a straight line",
        arguments: [
            ("level", 0.035, 0.81), ("climbing", 0.038, 0.86), ("descending", 0.032, 0.91), ("turning", 0.150, 0.51),
            ("landing", 0.033, 0.61),
        ] as [(String, NauticalMiles, Double)]
    )
    func matchPredictions(situation: String, medianError: NauticalMiles, shareOfStraightLine: Double) throws {
        let elapsed: Seconds = 30
        var errors: [NauticalMiles] = []
        var straightLineErrors: [NauticalMiles] = []
        for flight in try Recording.load().flights where flight.situation == situation {
            var track = try flight.track()
            let position = try flight.position(after: elapsed)
            let (trajectory, projection) = try prediction(of: track)
            let point = trajectory.point(at: Timestamp(seconds: elapsed)) ?? trajectory.end
            errors.append(projection.coordinate(of: point.position).distance(to: position))
            track.kinematics = nil
            straightLineErrors.append(track.position(at: Timestamp(seconds: elapsed)).distance(to: position))
        }
        #expect(errors.count >= 200)
        #expect(errors.sorted()[errors.count / 2] < medianError)
        #expect(errors.reduce(0, +) < shareOfStraightLine * straightLineErrors.reduce(0, +))
    }

    @Test("land on the predicted runway at the predicted time")
    func landAsPredicted() throws {
        var delays: [Seconds] = []
        var wrongRunways: [String] = []
        for flight in try Recording.load().flights {
            guard let landing = flight.landing,
                let prediction = try prediction(of: flight.track()).trajectory.landing
            else { continue }
            if prediction.runway.name == landing.runway {
                delays.append(landing.time - prediction.time.seconds)
            } else {
                wrongRunways.append("\(prediction.runway.name) instead of \(landing.runway)")
            }
        }
        #expect(delays.count > 150, "Of 200 that land within five minutes")
        #expect(wrongRunways.count < 8, "\(wrongRunways)")
        // The first position on the ground follows about 20 seconds after the threshold.
        #expect(delays.count { (5...35).contains($0) } > 120)
    }
}
