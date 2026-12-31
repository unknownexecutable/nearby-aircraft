import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// Real events of December 17 and 26, 2026, from the archive of adsb.lol (Open Database License 1.0).
@Suite("Recorded events")
struct RecordedEventTests {
    struct Recording: Decodable, CustomTestStringConvertible {
        struct Aircraft: Decodable {
            let type: ShortCode
            let isMilitary: Bool
            let points: [Point]
        }

        struct Point: Decodable {
            let report: PositionReport

            /// Time, latitude, longitude, altitude or `ground`, speed, heading, vertical rate and the quality of the position.
            init(from decoder: any Decoder) throws {
                var values = try decoder.unkeyedContainer()
                let time = try values.decode(Double.self)
                let position = Coordinate(
                    clampingLatitude: try values.decode(Double.self),
                    longitude: try values.decode(Double.self)
                )
                var report = PositionReport(address: .test, position: position, timestamp: Timestamp(seconds: time))
                if let altitude = try? values.decode(Double.self) {
                    report.altitude = .feet(altitude)
                } else {
                    _ = try values.decode(String.self)
                    report.altitude = .ground
                }
                report.groundSpeed = try values.decode(Double.self)
                report.heading = try values.decodeNil() ? nil : values.decode(Double.self)
                report.verticalRate = try values.decode(Double.self)
                switch try values.decode(Int.self) {
                case 0: report.source = .mlat
                case 1: (report.source, report.isNavigationDegraded) = (.adsb, true)
                case 2: report.source = .adsb
                default: report.source = .tisb
                }
                self.report = report
            }
        }

        let name: String
        let kind: SkyEvent.Kind?
        let runway: String?
        let aircraft: [Aircraft]

        var testDescription: String { name }

        static let all = Result {
            try JSONDecoder().decode([Recording].self, from: TestFiles.data("Fixtures/recorded-events.json"))
        }
    }

    @Test("are noticed", arguments: try Recording.all.get())
    func noticesEvents(recording: Recording) async throws {
        let store = TrackStore()
        let reports = recording.aircraft.enumerated().flatMap { index, aircraft in
            aircraft.points.map { point in
                var report = point.report
                report.address = AircraftAddress(rawValue: UInt32(index + 1))
                (report.type, report.isMilitary) = (aircraft.type, aircraft.isMilitary)
                report.callsign = aircraft.isMilitary ? "RCH1" : "BAW1"
                return report
            }
        }
        let end = try #require(reports.map(\.timestamp.seconds).max())
        var observations: [EventObservation] = []
        for time in stride(from: 10, through: end, by: 10) {
            let scan = reports.filter { (time - 10..<time).contains($0.timestamp.seconds) }
            await store.ingest(.test(scan, after: time))
            observations += EventDetector(await store.airborneAircraft(at: Timestamp(seconds: time))).observations
        }
        #expect(Set(observations.map(\.kind)) == Set([recording.kind].compactMap(\.self)))
        #expect(observations.first?.runway == recording.runway)
        let participants = observations.map(\.aircraft.count).max() ?? 0
        #expect(
            participants >= (recording.kind == .interference ? 3 : recording.kind == nil ? 0 : recording.aircraft.count)
        )
    }
}
