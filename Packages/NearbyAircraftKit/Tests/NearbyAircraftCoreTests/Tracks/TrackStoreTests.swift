import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Track store")
struct TrackStoreTests {
    private let store = TrackStore()

    /// Merges a report, and returns the track of its aircraft.
    @discardableResult
    private func ingest(_ report: PositionReport) async throws -> Track {
        await store.ingest(.test([report], after: report.timestamp.seconds))
        return try #require(store.snapshot[report.address])
    }

    // MARK: Merging

    @Test("combines what several reports say about an aircraft")
    func mergesReports() async throws {
        try await ingest(
            .test {
                $0.callsign = "SWA1"
                $0.selectedAltitude = 5000
            }
        )
        let track = try await ingest(
            .test(after: 1) {
                $0.type = "B738"
                $0.altitude = .unknown
            }
        )
        #expect(track.callsign == "SWA1")
        #expect(track.type == "B738")
        #expect(track.airframe == .narrowbody)
        #expect(track.altitude == .feet(10_000))
        #expect(track.selectedAltitude == 5000)
    }

    @Test("knows a military aircraft by its type as soon as one of the reports contains the type")
    func recognizesMilitaryTypes() async throws {
        #expect(try await !ingest(.test()).isMilitary)
        #expect(try await ingest(.test(after: 1) { $0.type = "C17" }).isMilitary)
    }

    @Test("forgets values that no report has contained for 70 seconds, but not the callsign")
    func forgetsOldValues() async throws {
        try await ingest(
            .test {
                $0.callsign = "SWA1"
                $0.selectedAltitude = 5000
            }
        )
        func track(after elapsed: Seconds) async throws -> Track {
            try await ingest(
                .test(after: elapsed) {
                    $0.altitude = .unknown
                    $0.groundSpeed = nil
                }
            )
        }
        #expect(try await track(after: 60).selectedAltitude == 5000)
        let track = try await track(after: 70)
        #expect(track.selectedAltitude == nil)
        #expect(track.altitude == .unknown)
        #expect(track.callsign == "SWA1")
    }

    @Test("keeps the speed for 70 seconds if a report leaves it out")
    func keepsSpeed() async throws {
        func speed(after elapsed: Seconds, reported: Knots?) async throws -> Knots {
            try await ingest(.test(after: elapsed) { $0.groundSpeed = reported }).groundSpeed
        }
        #expect(try await speed(after: 0, reported: 420) == 420)
        #expect(try await speed(after: 10, reported: nil) == 420)
        #expect(try await speed(after: 69, reported: nil) == 420)
        #expect(try await speed(after: 70, reported: nil) == 0)
        #expect(try await speed(after: 80, reported: 40) == 40)
        #expect(try await speed(after: 85, reported: 0) == 0, "A helicopter hovers.")
    }

    @Test("ignores a speed that is very different and does not fit the distance between the positions")
    func ignoresImpossibleSpeeds() async throws {
        /// The speed in a report about an aircraft that really flies north at 120 knots, or at another speed.
        func speed(after elapsed: Seconds, reported: Knots, distance: NauticalMiles) async throws -> Knots {
            let position = Coordinate(clampingLatitude: 37 + distance / 60, longitude: -122)
            return try await ingest(.test(at: position, after: elapsed) { $0.groundSpeed = reported }).groundSpeed
        }
        #expect(try await speed(after: 0, reported: 118, distance: 0) == 118)
        #expect(try await speed(after: 6, reported: 1727, distance: 0.2) == 118)
        #expect(try await speed(after: 12, reported: 1727, distance: 0.4) == 118, "Also if the server repeats it.")
        #expect(try await speed(after: 12, reported: 1727, distance: 0.4) == 118, "Also with the same position.")
        #expect(try #require(store.snapshot[.test]?.kinematics?.acceleration) == 0)
        #expect(try await speed(after: 18, reported: 121, distance: 0.6) == 121)
        #expect(try await speed(after: 24, reported: 5, distance: 0.8) == 121)

        // The last speed can also be the wrong one, or the aircraft has just taken off.
        #expect(try await speed(after: 30, reported: 300, distance: 1.3) == 300)
    }

    @Test("ignores an altitude that no aircraft could have reached, unless it stays")
    func ignoresImpossibleAltitudes() async throws {
        func altitude(after elapsed: Seconds, reported: Feet) async throws -> Feet? {
            try await ingest(.test(after: elapsed) { $0.altitude = .feet(reported) }).altitude.feet
        }
        #expect(try await altitude(after: 0, reported: 37_925) == 37_925)
        #expect(try await altitude(after: 5, reported: 2300) == 37_925)
        #expect(try await altitude(after: 10, reported: 38_075) == 38_075)
        #expect(try await altitude(after: 15, reported: 40_500) == 40_500, "A fighter could do that.")

        for elapsed in stride(from: 20.0, to: 85, by: 5) {
            #expect(try await altitude(after: elapsed, reported: 5000) == 40_500, "after \(elapsed) seconds")
        }
        #expect(try await altitude(after: 90, reported: 5000) == 5000)
    }

    @Test("believes that an aircraft is on the ground if it is on a runway, hardly moves, or says so for 20 seconds")
    func confirmsLandings() async throws {
        /// Whether an aircraft that has just been at an altitude is on the ground some seconds later.
        func isOnGround(
            after elapsed: Seconds,
            from altitude: Feet,
            at place: Coordinate,
            speed: Knots
        ) async throws -> Bool {
            let store = TrackStore()
            for (time, altitude) in [(0, .feet(altitude)), (elapsed, .ground)] as [(Seconds, Altitude)] {
                let report = PositionReport.test(at: place, after: time) {
                    ($0.altitude, $0.groundSpeed) = (altitude, speed)
                }
                await store.ingest(.test([report], after: time))
            }
            return try #require(store.snapshot[.test]).altitude.isGround
        }
        let runway = Coordinate(clampingLatitude: 37.6211, longitude: -122.3753)
        #expect(try await isOnGround(after: 5, from: 100, at: runway, speed: 130))
        #expect(try await !isOnGround(after: 5, from: 1500, at: runway, speed: 130))

        // Students who practice stalls fly so slowly that the transponder takes it for the ground.
        let ocean = Coordinate(clampingLatitude: 37.6, longitude: -122.7)
        #expect(try await !isOnGround(after: 20, from: 3000, at: ocean, speed: 45))
        #expect(try await isOnGround(after: 25, from: 3000, at: ocean, speed: 45))
        #expect(try await isOnGround(after: 5, from: 500, at: ocean, speed: 4), "on a ship")
    }

    @Test("completes a track with a report that arrives late, but does not move the aircraft back")
    func acceptsLateReports() async throws {
        let position = Coordinate(clampingLatitude: 37.77, longitude: -122.41)
        try await ingest(.test(at: position, after: 5) { $0.squawk = nil })
        let track = try await ingest(.test { ($0.squawk, $0.source) = (.emergency, .adsb) })
        #expect(track.isInDistress)
        #expect(track.position == position)
        #expect(track.timestamp == Timestamp(seconds: 5))
    }

    @Test("ends an emergency when the crew selects another code, but not when the code is missing")
    func endsEmergency() async throws {
        #expect(try await ingest(.test { ($0.squawk, $0.source) = (.emergency, .adsb) }).isInDistress)
        #expect(try await ingest(.test(after: 5)).isInDistress)
        #expect(try await !ingest(.test(after: 10) { $0.squawk = Squawk("1200") }).isInDistress)
    }

    @Test("accepts an impossible jump only if a second report confirms it")
    func verifiesJumps() async throws {
        let farAway = Coordinate(clampingLatitude: 10, longitude: 20)
        func position(_ reported: Coordinate, after elapsed: Seconds) async throws -> Coordinate {
            try await ingest(.test(at: reported, after: elapsed)).position
        }
        #expect(try await position(.sanFrancisco, after: 0) == .sanFrancisco)
        #expect(try await position(farAway, after: 5) == .sanFrancisco)
        #expect(try await position(.sanFrancisco, after: 10) == .sanFrancisco)
        #expect(try await position(farAway, after: 15) == .sanFrancisco)
        #expect(try await position(farAway, after: 20) == farAway)
        #expect(try await position(.sanFrancisco, after: 95) == .sanFrancisco, "It has not been seen for a while.")
    }

    @Test("estimates the turn rate from the state about five seconds ago")
    func estimatesTurnRate() async throws {
        for elapsed in stride(from: 0.0, through: 10, by: 1) {
            let track = try await ingest(.test(after: elapsed) { $0.heading = 90 + 2 * elapsed })
            guard elapsed >= 5 else { continue }
            let turnRate = try #require(track.kinematics).turnRate
            #expect(abs(turnRate - 2) < 0.05, "after \(elapsed) seconds")
        }
    }

    @Test("recognizes that a turn becomes tighter")
    func extrapolatesTurnRate() async throws {
        for (elapsed, heading) in [(0, 90), (5, 95), (10, 105)] as [(Seconds, Degrees)] {
            try await ingest(.test(after: elapsed) { $0.heading = heading })
        }
        let kinematics = try #require(store.snapshot[.test]?.kinematics)
        #expect(abs(kinematics.turnRate - 2.5) < 0.01, "2 degrees per second in the last interval, 1 in the one before")
    }

    @Test("trusts the bank angle more than the headings if they are far apart")
    func usesBankAngle() async throws {
        // At 300 knots, a bank angle of 28.8 degrees is a turn of two degrees per second.
        func turnRate(after elapsed: Seconds) async throws -> Double {
            let track = try await ingest(
                .test(after: elapsed) { ($0.heading, $0.groundSpeed, $0.rollAngle) = (90, 300, 28.8) }
            )
            return try #require(track.kinematics).turnRate
        }
        #expect(try await abs(turnRate(after: 0) - 2) < 0.01, "A single report is enough.")
        #expect(try await abs(turnRate(after: 5) - 1) < 0.01, "The headings have not changed yet.")
        #expect(try await abs(turnRate(after: 65) - 2) < 0.01)
    }

    @Test("does not take the way to the runway for a turn after the takeoff")
    func ignoresTurnsOnGround() async throws {
        try await ingest(.test { ($0.altitude, $0.heading, $0.groundSpeed) = (.ground, 0, 15) })
        try await ingest(.test(after: 5) { ($0.altitude, $0.heading, $0.groundSpeed) = (.ground, nil, 90) })
        let track = try await ingest(.test(after: 15) { ($0.altitude, $0.groundSpeed) = (.feet(300), 150) })
        #expect(track.kinematics == nil)
    }

    @Test("does not know the turn rate if a report has no heading for a while")
    func requiresCurrentHeading() async throws {
        for elapsed in [0.0, 5] { try await ingest(.test(after: elapsed) { $0.heading = 90 + 2 * elapsed }) }
        let recent = try await ingest(.test(after: 15) { $0.heading = nil })
        #expect(try abs(#require(recent.kinematics).turnRate - 2) < 0.05)
        #expect(try await ingest(.test(after: 21) { $0.heading = nil }).kinematics == nil)
    }

    @Test(
        "estimates where a turning aircraft is as the flight model does, also minutes after its last report",
        arguments: [5, 20, 60, 196] as [Seconds]
    )
    func estimatesPosition(elapsed: Seconds) async throws {
        for time in stride(from: 0.0, through: 10, by: 5) {
            try await ingest(.test(after: time) { ($0.heading, $0.groundSpeed) = (90 + 1.2 * time, 400) })
        }
        let track = try #require(store.snapshot[.test])
        let time = track.timestamp + elapsed
        let runways = RunwaySet(projection: LocalProjection(center: track.position), runways: [])
        let trajectory = try #require(track.trajectory(from: time, among: runways, magneticVariation: nil))
        let position = runways.projection.point(of: track.position(at: time))
        let expected = trajectory.points[0].position
        #expect(position.distance > elapsed / 12)
        #expect(hypot(position.x - expected.x, position.y - expected.y) < 0.02 * position.distance)
    }

    @Test("can create a snapshot of a list that contains an aircraft twice")
    func toleratesRepeatedAddress() {
        let snapshot = TrackSnapshot(of: [.test(), .test { $0.callsign = "SWA1" }])
        #expect(snapshot[.test]?.callsign == "SWA1")
    }

    // MARK: Duplicates

    @Test("hides an aircraft that a ground station rebroadcasts under another address")
    func hidesDuplicates() async {
        let rebroadcast = AircraftAddress(rawValue: 1 << 24 | 0xA00001)
        let nearby = Coordinate(clampingLatitude: 37.775, longitude: -122.42)
        await store.ingest(.test([.test(), .test(rebroadcast, at: nearby) { $0.altitude = .feet(10_300) }]))
        #expect(store.snapshot[rebroadcast] == nil)

        await store.ingest(.test([.test(rebroadcast, at: nearby, after: 5) { $0.altitude = .feet(12_000) }], after: 5))
        #expect(store.snapshot[rebroadcast] != nil, "It is another aircraft, 2,000 feet higher.")
        #expect(store.snapshot[.test] != nil)
    }

    @Test("hides exactly those that are close to an aircraft with a real address, anywhere in the world")
    func comparesAllAircraft() async {
        var random = SeededGenerator(seed: 21)
        var reports: [PositionReport] = []
        for number in 0..<600 as Range<UInt32> {
            // Some are close to the antimeridian, and some close to a pole.
            let place = Coordinate(
                clampingLatitude: [0, 47.3, -72, 89.99].randomElement(using: &random) ?? 0,
                longitude: [-122, 180, -179.999].randomElement(using: &random) ?? 0
            )
            let real = LocalProjection(center: place).coordinate(
                of: LocalPoint(x: .random(in: -9...9, using: &random), y: .random(in: -9...9, using: &random))
            )
            let copy = LocalProjection(center: real).coordinate(
                of: LocalPoint(x: .random(in: -0.7...0.7, using: &random), y: .random(in: -0.7...0.7, using: &random))
            )
            reports.append(.test(AircraftAddress(rawValue: 0xA00000 + number), at: real))
            reports.append(
                .test(AircraftAddress(rawValue: 1 << 24 | number), at: copy) {
                    $0.altitude = .feet(10_000 + .random(in: -700...700, using: &random))
                }
            )
        }
        await store.ingest(.test(reports))
        let real = reports.filter { !$0.address.isSynthetic }
        let duplicates = reports.filter { report in
            report.address.isSynthetic
                && real.contains {
                    $0.position.distance(to: report.position) < 0.5
                        && abs((report.altitude.feet ?? 0) - ($0.altitude.feet ?? 0)) <= 500
                }
        }
        #expect((100..<500).contains(duplicates.count))
        #expect(store.snapshot.tracks.count == reports.count - duplicates.count)
        #expect(duplicates.allSatisfy { store.snapshot[$0.address] == nil })
    }

    // MARK: Removing

    @Test("removes aircraft that are too old, also without a scan")
    func removesExpiredTracks() async {
        let store = TrackStore()
        await store.ingest(.test([.test()]))
        await store.removeExpiredTracks(at: Timestamp(seconds: 480))
        #expect(store.snapshot.tracks.count == 1)
        #expect(store.snapshot.revision == 1, "Nothing has changed.")
        await store.removeExpiredTracks(at: Timestamp(seconds: 481))
        #expect(store.snapshot.tracks.isEmpty)
        #expect(store.snapshot.revision == 2)
    }

    @Test("does not take an empty scan of another area for a confirmation")
    func comparesAreas() async {
        let store = TrackStore()
        let addresses = (0..<10).map { AircraftAddress(rawValue: 0xA00000 + $0) }
        await store.ingest(.test(addresses.map { .test($0) }))
        func ingestEmptyScan(_ provider: FeedProvider, radius: NauticalMiles, at time: Double) async {
            let area = CoverageArea(center: .sanFrancisco, radius: radius)
            await store.ingest(
                TrafficScan(provider: provider, coverage: area, timestamp: Timestamp(seconds: time), reports: [])
            )
        }
        await ingestEmptyScan(.adsbLol, radius: 50, at: 100)
        await ingestEmptyScan(.adsbFi, radius: 60, at: 105)
        #expect(store.snapshot.tracks.count == 10)
        await ingestEmptyScan(.adsbLol, radius: 60, at: 110)
        #expect(store.snapshot.tracks.isEmpty)
    }

    @Test("removes aircraft that a scan of their area no longer contains")
    func removesMissingAircraft() async {
        let addresses = (0..<30).map { AircraftAddress(rawValue: 0xA00000 + $0) }
        let area = CoverageArea(center: .sanFrancisco, radius: 50)
        let distantAircraft = AircraftAddress(rawValue: 0xB00000)

        // Returns the number of aircraft after a scan.
        func count(visible: Int, after elapsed: Seconds, from provider: FeedProvider = .adsbLol) async -> Int {
            let reports = addresses.prefix(visible).map {
                PositionReport.test($0, after: elapsed) { $0.groundSpeed = 0 }
            }
            await store.ingest(.test(reports, after: elapsed, from: provider, coverage: area))
            return store.snapshot.tracks.count
        }
        await store.ingest(.test([.test(distantAircraft, at: Coordinate(clampingLatitude: 50, longitude: 0))]))
        #expect(await count(visible: 30, after: 0) == 31)
        #expect(await count(visible: 20, after: 60) == 31, "They have been missing for too short a time.")
        #expect(await count(visible: 20, after: 90) == 21)

        // If all aircraft disappear at once, the feed is more likely to be wrong than the sky to be empty.
        #expect(await count(visible: 0, after: 200) == 21)
        #expect(await count(visible: 0, after: 210) == 21)
        #expect(await count(visible: 0, after: 220, from: .adsbFi) == 1, "Another provider confirms it.")
        #expect(store.snapshot[distantAircraft] != nil)
    }

    @Test("keeps an aircraft that only one of the providers receives until this one no longer reports it")
    func trustsProvider() async {
        let area = CoverageArea(center: .sanFrancisco, radius: 50)
        let addresses = (0..<5).map { AircraftAddress(rawValue: 0xA00000 + $0) }
        func count(visible: Int, after elapsed: Seconds, from provider: FeedProvider) async -> Int {
            let reports = addresses.prefix(visible).map {
                PositionReport.test($0, after: elapsed) { $0.groundSpeed = 0 }
            }
            await store.ingest(.test(reports, after: elapsed, from: provider, coverage: area))
            return store.snapshot.tracks.count
        }
        #expect(await count(visible: 5, after: 0, from: .adsbLol) == 5)
        #expect(await count(visible: 4, after: 97, from: .adsbFi) == 5)
        #expect(await count(visible: 5, after: 194, from: .adsbLol) == 5)
        #expect(await count(visible: 4, after: 291, from: .adsbFi) == 5)
        #expect(await count(visible: 4, after: 388, from: .adsbLol) == 4)
        // Both have reported the others.
        #expect(await count(visible: 3, after: 485, from: .adsbFi) == 3)

        #expect(await count(visible: 5, after: 500, from: .adsbLol) == 5)
        #expect(await count(visible: 3, after: 735, from: .adsbFi) == 5)
        #expect(await count(visible: 3, after: 745, from: .adsbFi) == 3, "The other provider is not asked any more.")
    }

    @Test("removes every aircraft after eight minutes without a report")
    func removesOldTracks() async {
        await store.ingest(.test([.test()]))
        await store.ingest(.test([], after: 479))
        #expect(store.snapshot[.test] != nil)
        await store.ingest(.test([], after: 481))
        #expect(store.snapshot[.test] == nil)
    }

    // MARK: History

    @Test("remembers the path of the last half hour, with a point every ten seconds")
    func recordsHistory() async throws {
        for elapsed in stride(from: 0.0, through: 3600, by: 5) {
            try await ingest(.test(after: elapsed) { $0.groundSpeed = 0 })
        }
        let history = await store.history(of: .test)
        #expect(history.map(\.timestamp.seconds) == Array(stride(from: 1800, through: 3600, by: 10)))
        #expect(history.last?.altitude == .feet(10_000))
        #expect(await store.history(of: AircraftAddress(rawValue: 1)).isEmpty)
    }

    // MARK: Snapshots

    @Test("publishes snapshots that never change and tell which tracks are new")
    func publishesSnapshots() async throws {
        let other = AircraftAddress(rawValue: 0xA00002)
        await store.ingest(.test([.test(), .test(other)]))
        let first = store.snapshot
        await store.ingest(.test([.test(after: 1) { $0.callsign = "SWA1" }], after: 1))
        #expect(first[.test]?.callsign == "")
        #expect(store.snapshot[.test]?.callsign == "SWA1")
        #expect(store.snapshot.revision > first.revision)
        #expect(store.snapshot.tracks.values.filter { $0.revision > first.revision }.map(\.address) == [.test])
    }

    @Test("finds aircraft where they are now, not where they were at their last report")
    func searchesArea() async {
        await store.ingest(.test([.test()]))
        // 400 knots for 9 minutes are 60 miles.
        let later = Timestamp(seconds: 540)
        let east = Coordinate(clampingLatitude: 37.77, longitude: -121.155)
        #expect(store.snapshot.tracks(in: BoundingBox(around: east, radius: 5), at: later).count == 1)
        #expect(store.snapshot.tracks(in: BoundingBox(around: east, radius: 5), at: .zero).isEmpty)
    }
}
