import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Merged tracks, compared with the reference data")
struct TrackMergingReferenceTests {
    /// The number of tracks that differ for a known reason.
    private struct KnownDifferences {
        /// In the reference data, a helicopter becomes an airplane if the newer report has no type.
        var helicopters = 0
        /// In the reference data, an emergency remains although the crew has selected another code.
        var emergencies = 0
        /// In the reference data, a callsign that is missing in the newer report is lost.
        var names = 0
    }

    @Test("agree after two scans of the same area")
    func matchesReference() async throws {
        var known = KnownDifferences()
        var count = 0
        let references: [MergedScansReference] = try TestFiles.reference("merged-scans")
        for (index, reference) in references.enumerated() {
            let now = Timestamp(seconds: reference.date)
            let snapshot = await mergedSnapshot(reference, at: now)
            #expect(snapshot.tracks.count == reference.tracks.count, "case \(index)")

            for expected in reference.tracks {
                let context = "case \(index), aircraft \(expected.address)"
                let track = try #require(snapshot[expected.address], "\(context)")
                let newerReport = reference.secondReports.first { $0.address == expected.address }
                if track.airframe == .helicopter, let newerReport, newerReport.airframe != .helicopter {
                    known.helicopters += 1
                    continue
                }
                compare(track, expected, &known, context)
                count += 1
            }
        }
        #expect(count > 450)
        #expect(known.helicopters < 10)
        #expect(known.emergencies < 10)
        #expect(known.names < 30)
    }

    private func mergedSnapshot(_ reference: MergedScansReference, at now: Timestamp) async -> TrackSnapshot {
        let store = TrackStore()
        for (list, time) in [(reference.firstList, now - reference.interval), (reference.secondList, now)] {
            await store.ingest(.test(reference.reports(in: list, at: time), after: time.seconds))
        }
        return store.snapshot
    }

    private func compare(
        _ track: Track,
        _ expected: MergedScansReference.Aircraft,
        _ known: inout KnownDifferences,
        _ context: String
    ) {
        // The position and the heading depend on the flight model, which `RecordedFlightTests` compares with real flights.
        #expect((track.heading == nil) == (expected.heading == nil), "\(context)")
        #expect(track.altitude == expected.altitude.altitude, "\(context)")
        #expect(track.verticalRate == expected.verticalRate, "\(context)")
        #expect(track.selectedAltitude == expected.selectedAltitude, "\(context)")
        #expect(track.groundSpeed == expected.groundSpeed, "\(context)")
        #expect(track.type == expected.type, "\(context)")
        #expect(track.category == expected.category, "\(context)")
        // The reference data does not know that only air forces fly some types.
        #expect(track.isMilitary == expected.isMilitary || Atlas.bundled.isMilitary(track.type), "\(context)")
        if track.squawk?.isDistressSignal ?? false != expected.isInDistress {
            known.emergencies += 1
            #expect(track.squawk != nil, "\(context)")
        }
        if track.name != expected.name {
            known.names += 1
            let alternatives = [track.registration.string, track.address.digits.uppercased()]
            #expect(alternatives.contains(expected.name), "\(context)")
        }
    }
}
