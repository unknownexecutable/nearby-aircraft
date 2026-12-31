import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Event detector")
struct EventDetectorTests {
    private static let losAngeles = Coordinate(clampingLatitude: 34.05, longitude: -118.26)

    private func aircraft(
        _ type: ShortCode,
        at start: Coordinate = losAngeles,
        address: UInt32 = 1,
        altitude: Feet,
        speed: Knots,
        turnRate: Double = 0,
        verticalRate: FeetPerMinute = 0,
        isMilitary: Bool = false
    ) -> SimulatedAircraft {
        SimulatedAircraft(
            address: AircraftAddress(rawValue: address),
            callsign: ShortCode("TEST\(address)"),
            type: type,
            category: .empty,
            start: start,
            heading: 0,
            groundSpeed: speed,
            altitude: altitude,
            verticalRate: verticalRate,
            turnRate: turnRate,
            isMilitary: isMilitary
        )
    }

    /// Returns what is noticed when some aircraft have flown for a while.
    private func observations(
        of aircraft: [SimulatedAircraft],
        after duration: Seconds,
        _ change: (inout PositionReport) -> Void = { _ in }
    ) async -> [EventObservation] {
        let store = TrackStore()
        for time in stride(from: 0, through: duration, by: 10) {
            let reports = aircraft.map { aircraft in
                var report = aircraft.position(after: time).report(timestamp: Timestamp(seconds: time))
                change(&report)
                return report
            }
            await store.ingest(.test(reports, after: time))
        }
        return EventDetector(await store.airborneAircraft(at: Timestamp(seconds: duration))).observations
    }

    private func kinds(
        of aircraft: SimulatedAircraft...,
        after duration: Seconds,
        _ change: (inout PositionReport) -> Void = { _ in }
    ) async -> [SkyEvent.Kind] {
        await observations(of: aircraft, after: duration, change).map(\.kind)
    }

    // MARK: Circles and laps

    @Test("notices a helicopter after one and a half circles, and knows their center")
    func noticesCirclingHelicopter() async throws {
        let helicopter = aircraft("AS50", altitude: 1500, speed: 60, turnRate: 5)
        #expect(await kinds(of: helicopter, after: 100).isEmpty)
        let observation = try #require(await observations(of: [helicopter], after: 120).first)
        #expect(observation.kind == .circling)
        // The radius is 0.19 miles.
        let center = LocalProjection(center: Self.losAngeles).coordinate(of: LocalPoint(x: 0.19, y: 0))
        #expect(observation.place.distance(to: center) < 0.1)
        #expect(observation.start < Timestamp(seconds: 15))
    }

    @Test("notices a helicopter that does not leave a place for five minutes, unless it is parked")
    func noticesHoveringHelicopter() async {
        #expect(await kinds(of: aircraft("AS50", altitude: 1500, speed: 10), after: 290).isEmpty)
        #expect(await kinds(of: aircraft("AS50", altitude: 1500, speed: 10), after: 310) == [.circling])
        #expect(await kinds(of: aircraft("AS50", altitude: 1500, speed: 90), after: 310).isEmpty)
        #expect(await kinds(of: aircraft("AS50", altitude: 1500, speed: 0), after: 600).isEmpty)
    }

    @Test("does not mind the traffic pattern of an airport")
    func ignoresTrafficPattern() async throws {
        let burbank = try #require(Atlas.bundled.airport("BUR")).coordinate
        #expect(
            await kinds(of: aircraft("AS50", at: burbank, altitude: 1800, speed: 60, turnRate: 5), after: 300).isEmpty
        )
        #expect(
            await kinds(of: aircraft("C172", at: burbank, altitude: 1800, speed: 90, turnRate: 3), after: 600).isEmpty
        )
    }

    @Test("notices a light aircraft only after four circles, because students practice them")
    func noticesCirclingLightAircraft() async {
        let light = aircraft("C172", altitude: 3000, speed: 90, turnRate: 3)
        #expect(await kinds(of: light, after: 460).isEmpty)
        #expect(await kinds(of: light, after: 490) == [.circling])
        #expect(await kinds(of: aircraft("BE20", altitude: 3000, speed: 120, turnRate: 3), after: 250) == [.circling])
    }

    @Test("notices an airliner that waits for its approach after one and a half laps")
    func noticesHolding() async {
        let airliner = aircraft("B738", altitude: 9000, speed: 230, turnRate: 0.7)
        #expect(await kinds(of: airliner, after: 760).isEmpty)
        #expect(await kinds(of: airliner, after: 780) == [.holding])
        #expect(await kinds(of: aircraft("B738", altitude: 9000, speed: 230, turnRate: 0.3), after: 1500).isEmpty)
        // Aircraft that fight a fire fly smaller circles.
        #expect(
            await kinds(of: aircraft("C130", altitude: 9000, speed: 180, turnRate: 2), after: 780) == [.circling]
        )
    }

    @Test(
        "notices a military aircraft that turns around at a high altitude, and knows tankers",
        arguments: [
            ("K35R", true, SkyEvent.Kind.refueling), ("B762", true, .refueling), ("P8", true, .militaryLaps),
            ("B762", false, nil), ("T38", true, nil),
        ] as [(ShortCode, Bool, SkyEvent.Kind?)]
    )
    func noticesLaps(type: ShortCode, isMilitary: Bool, kind: SkyEvent.Kind?) async {
        let lap = aircraft(type, altitude: 25_000, speed: 400, turnRate: 1, isMilitary: isMilitary)
        #expect(await kinds(of: lap, after: 170).isEmpty)
        #expect(await kinds(of: lap, after: 200) == [kind].compactMap(\.self))
    }

    @Test("joins helicopters above the same place")
    func joinsHelicopters() async throws {
        let north = LocalProjection(center: Self.losAngeles).coordinate(of: LocalPoint(x: 0, y: 1.2))
        let helicopters = [
            aircraft("AS50", altitude: 1500, speed: 60, turnRate: 5),
            aircraft("B407", at: north, address: 2, altitude: 2000, speed: 60, turnRate: -5),
        ]
        let observations = await observations(of: helicopters, after: 200)
        #expect(observations.count == 1)
        #expect(observations.first?.aircraft.count == 2)
    }

    // MARK: Formations

    /// Returns two aircraft next to each other.
    private func pair(
        _ type: ShortCode,
        distance: NauticalMiles,
        climb: Feet = 0,
        isMilitary: Bool = false
    ) -> [SimulatedAircraft] {
        let east = LocalProjection(center: Self.losAngeles).coordinate(of: LocalPoint(x: distance, y: 0))
        return [
            aircraft(type, altitude: 9000, speed: 200, isMilitary: isMilitary),
            aircraft(type, at: east, address: 2, altitude: 9000 + climb, speed: 200, isMilitary: isMilitary),
        ]
    }

    @Test("notices aircraft that fly side by side")
    func noticesFormations() async throws {
        #expect(await observations(of: pair("RV8", distance: 0.2), after: 170).isEmpty)
        let formation = try #require(await observations(of: pair("RV8", distance: 0.2), after: 190).first)
        #expect(formation.kind == .formation)
        #expect(formation.aircraft.map(\.address.rawValue) == [1, 2])
        #expect(formation.start == Timestamp(seconds: 0))
        #expect(await observations(of: pair("RV8", distance: 0.8), after: 300).isEmpty)
        #expect(await observations(of: pair("RV8", distance: 0.2, climb: 1000), after: 300).isEmpty)

        let fighters = pair("F16", distance: 1.5, climb: 1000, isMilitary: true)
        #expect(await observations(of: fighters, after: 100).map(\.kind) == [.formation])
        #expect(await observations(of: pair("B738", distance: 0.3), after: 300).isEmpty, "Parallel approaches")
    }

    // MARK: Other events

    @Test("notices a missed approach, and names the runway")
    func noticesGoAround() async throws {
        let approach = try SimulatedAircraft.approaching("DEN 16R", callsign: "UAL1")
        let store = TrackStore()
        func fly(_ aircraft: SimulatedAircraft, from start: Seconds, to end: Seconds) async {
            for time in stride(from: start, to: end, by: 10) {
                let report = aircraft.position(after: time - start).report(timestamp: Timestamp(seconds: time))
                await store.ingest(.test([report], after: time))
            }
        }
        func observations(at time: Seconds) async -> [EventObservation] {
            EventDetector(await store.airborneAircraft(at: Timestamp(seconds: time))).observations
        }
        await fly(approach, from: 0, to: 190)
        #expect(await observations(at: 180).isEmpty)

        var climb = approach
        let lowest = approach.position(after: 180)
        (climb.start, climb.altitude, climb.verticalRate) = (lowest.coordinate, lowest.altitude.feet ?? 0, 2000)
        await fly(climb, from: 190, to: 220)
        let goAround = try #require(await observations(at: 210).first)
        #expect(goAround.kind == .goAround)
        #expect(goAround.runway == "DEN 16R")
        #expect(goAround.start == Timestamp(seconds: 180))
    }

    @Test(
        "does not mention a missed approach that is most likely practice",
        arguments: ["UAL1", "N123AB"] as [ShortCode]
    )
    func ignoresPractice(callsign: ShortCode) async throws {
        var approach = try SimulatedAircraft.approaching("DEN 16R", callsign: callsign)
        approach.type = callsign.isAirlineCallsign ? "GLF5" : "B738"
        var climb = approach
        let lowest = approach.position(after: 180)
        (climb.start, climb.altitude, climb.verticalRate) = (lowest.coordinate, lowest.altitude.feet ?? 0, 2000)
        let store = TrackStore()
        for time in stride(from: 0, through: 210, by: 10) as StrideThrough<Seconds> {
            let position = time <= 180 ? approach.position(after: time) : climb.position(after: time - 180)
            await store.ingest(.test([position.report(timestamp: Timestamp(seconds: time))], after: time))
        }
        #expect(EventDetector(await store.airborneAircraft(at: Timestamp(seconds: 210))).observations.isEmpty)
    }

    @Test("does not take a takeoff for a missed approach")
    func ignoresTakeoffs() async throws {
        let departure = try SimulatedAircraft.departing("DEN 16R", callsign: "UAL1", distance: 0.8)
        #expect(await kinds(of: departure, after: 60).isEmpty)
    }

    @Test("notices a jet that descends much faster than usual")
    func noticesRapidDescent() async {
        func airliner(_ rate: FeetPerMinute) -> SimulatedAircraft {
            aircraft("B738", altitude: 35_000, speed: 400, verticalRate: rate)
        }
        #expect(await kinds(of: airliner(-7500), after: 60) == [.rapidDescent])
        #expect(await kinds(of: airliner(-5000), after: 120).isEmpty)
        #expect(await kinds(of: aircraft("F16", altitude: 35_000, speed: 400, verticalRate: -7500), after: 60).isEmpty)
        // With fewer positions, the last one that is old enough can be from 70 seconds ago.
        let store = TrackStore()
        for time in [0.0, 35, 70] {
            let report = airliner(-5500).position(after: time).report(timestamp: Timestamp(seconds: time))
            await store.ingest(.test([report], after: time))
        }
        #expect(EventDetector(await store.airborneAircraft(at: Timestamp(seconds: 70))).observations.isEmpty)
    }

    @Test("notices supersonic flights, but only if the aircraft has sent its position itself")
    func noticesSupersonicFlight() async {
        let fighter = aircraft("X59", altitude: 45_000, speed: 800)
        #expect(await kinds(of: fighter, after: 60) { $0.source = .adsb } == [.supersonic])
        #expect(await kinds(of: fighter, after: 60) { $0.source = .mlat }.isEmpty)
    }

    @Test("notices the codes for an emergency")
    func noticesDistress() async {
        let airliner = aircraft("B738", altitude: 9000, speed: 300)
        func kinds(
            after duration: Seconds,
            from start: Seconds,
            _ source: PositionSource = .adsb
        ) async -> [SkyEvent.Kind] {
            await self.kinds(of: airliner, after: duration) { report in
                report.source = source
                report.squawk = report.timestamp >= Timestamp(seconds: start) ? .emergency : Squawk("2345")
            }
        }
        #expect(
            await kinds(after: 0, from: 0) == [.distress],
            "The crew has selected it before the aircraft was found."
        )
        #expect(await kinds(after: 150, from: 100).isEmpty, "The crew may only pass the code.")
        #expect(await kinds(after: 160, from: 100) == [.distress])
        #expect(await kinds(after: 300, from: 100, .mlat).isEmpty, "These codes are often wrong.")
    }

    @Test("notices when several aircraft lose their satellite navigation")
    func noticesInterference() async throws {
        func observations(count: UInt32, altitude: Feet, onlyMLAT: Bool = false) async -> [EventObservation] {
            let projection = LocalProjection(center: Self.losAngeles)
            let aircraft = (1...count).map { address in
                let start = projection.coordinate(of: LocalPoint(x: Double(address) * 30, y: 0))
                return self.aircraft("B738", at: start, address: address, altitude: altitude, speed: 420)
            }
            return await self.observations(of: aircraft, after: 200) { report in
                let isDisturbed = report.timestamp > Timestamp(seconds: 100)
                report.source = onlyMLAT || (isDisturbed && report.address.rawValue == 1) ? .mlat : .adsb
                report.isNavigationDegraded = isDisturbed
            }
        }
        let interference = try #require(await observations(count: 3, altitude: 30_000).first)
        #expect(interference.kind == .interference)
        #expect(interference.aircraft.count == 3)
        #expect(interference.start == Timestamp(seconds: 100))
        #expect(await observations(count: 2, altitude: 30_000).isEmpty, "It could be a broken receiver.")
        #expect(await observations(count: 3, altitude: 5000).isEmpty)
        #expect(await observations(count: 3, altitude: 30_000, onlyMLAT: true).isEmpty, "They never had any.")
    }
}
