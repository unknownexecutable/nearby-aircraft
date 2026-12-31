import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Lookout")
struct LookoutTests {
    /// From 120 miles until 32.7, where an aircraft at 35,000 feet is 10 degrees above the horizon.
    private static let timeUntilView: Seconds = (120 - 32.7) / 480 * 3600

    /// 120 miles south of San Francisco, on the way there at 480 knots.
    private func aircraft(_ type: ShortCode, callsign: ShortCode = "RCH1", heading: Degrees = 0) -> SimulatedAircraft {
        SimulatedAircraft(
            address: AircraftAddress(
                rawValue: UInt32(0xA00000 + type.string.utf8.reduce(0) { $0 * 7 + Int($1) } % 0xFFFF)
            ),
            callsign: callsign,
            type: type,
            start: Coordinate(clampingLatitude: 35.77, longitude: -122.42),
            heading: heading,
            groundSpeed: 480,
            altitude: 35_000
        )
    }

    /// Returns what is expected 20 seconds after the app has been opened, and when that is.
    private func expectedViews(
        _ aircraft: [SimulatedAircraft],
        routes: [String: [String]] = [:]
    ) throws -> (views: [UpcomingView], time: Timestamp) {
        let device = try TestDevice(sky: SimulatedSky(aircraft: aircraft))
        device.network.routes = routes
        let core = device.makeCore()
        return try device.run(core) {
            try device.advance(by: 20)
            #expect(device.network.violations == [])
            return (core.expectedViews.value, core.environment.clock.now)
        }
    }

    @Test("finds a rare type a quarter of an hour before it comes into view")
    func findsRareType() throws {
        let (views, time) = try expectedViews([aircraft("B52"), aircraft("B738"), aircraft("U2", heading: 180)])
        #expect(views.map(\.track.type) == ["B52"], "The 737 is common, and the U-2 flies away.")
        let view = try #require(views.first)
        // The simulated aircraft return to their start every ten minutes.
        let elapsed = time.seconds.truncatingRemainder(dividingBy: 600)
        #expect(abs(view.time - time - (Self.timeUntilView - elapsed)) < 15)
        #expect(abs(signedDegrees(view.position.azimuth - 180)) < 1)
    }

    @Test("does not expect an aircraft that lands before it comes into view")
    func considersRoute() throws {
        // Monterey is on the way, and Seattle behind the user.
        let landing = aircraft("BCS1", callsign: "DAL1")
        #expect(try expectedViews([landing], routes: ["DAL1": ["LAX", "MRY"]]).views.isEmpty)
        #expect(try expectedViews([landing], routes: ["DAL1": ["LAX", "SEA"]]).views.count == 1)
    }

    @Test("measures the upper air with everything that it sees")
    func measuresUpperAir() throws {
        let device = try TestDevice(sky: SimulatedSky(count: 300, around: .sanFrancisco, radius: 200, seed: 8))
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 600)
            let air = try #require(core.upperAir.value)
            #expect(air.aircraftCount > 60)
            // The simulated aircraft fly in the standard atmosphere, and all of them report the same wind.
            #expect(abs(air.temperature(at: 34_000) + 52.2) < 1.5)
            let wind = try #require(air.wind(at: 34_000))
            #expect(wind.isMeasured)
            #expect(abs(wind.direction - 291) < 0.01)
            #expect(abs(wind.speed - 43) < 0.01)
            core.setLocation(.denied)
            try device.advance(by: 1)
            #expect(core.upperAir.value == nil)
        }
    }

    @Test("waits only for types that the user has not seen yet")
    func skipsSeenTypes() throws {
        let start = Coordinate(clampingLatitude: 37.7, longitude: -122.42)
        var visible = aircraft("B52")
        (visible.start, visible.groundSpeed, visible.address) = (start, 150, .test)
        let device = try TestDevice(sky: SimulatedSky(aircraft: [visible]))
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 20)
            #expect(core.expectedViews.value.map(\.id) == [.test])
            try device.simulation.run { _ = try await core.addSighting(of: .test) }
            try device.advance(by: 250)
            #expect(core.expectedViews.value.isEmpty)
        }
    }

    @Test("first looks at the aircraft for the targets of the day, and only at those that can come into view")
    func choosesCandidates() {
        func reports(_ type: ShortCode, count: Int, from first: UInt32, south distance: Degrees) -> [PositionReport] {
            (0..<UInt32(count)).map { index in
                let position = Coordinate(clampingLatitude: 37.77 - distance, longitude: -122.42)
                return PositionReport.test(AircraftAddress(rawValue: first + index), at: position) {
                    ($0.type, $0.altitude, $0.groundSpeed, $0.heading) = (type, .feet(35_000), 480, 0)
                }
            }
        }
        let bombers = reports("B52", count: 30, from: 1, south: 2)
        let airliner = reports("B738", count: 1, from: 100, south: 2)
        let distantBomber = reports("B52", count: 1, from: 200, south: 4)
        let target = DailyTarget(goal: .type("B738"), difficulty: .medium)
        func candidates(_ reports: [PositionReport], _ targets: [DailyTarget]) -> [ShortCode] {
            Lookout.candidates(among: reports, for: AwaitedAircraft(nil, targets), around: .sanFrancisco).map(\.type)
        }
        #expect(candidates(bombers + airliner, [target]) == ["B738"] + Array(repeating: "B52", count: 19))
        #expect(candidates(airliner, []).isEmpty)
        #expect(candidates(distantBomber, []).isEmpty)
    }

    @Test("asks for a larger area every four minutes, and less often to save data")
    func savesData() throws {
        func requestCount(_ dataUsage: DataUsage) throws -> Int {
            let device = try TestDevice()
            let core = device.makeCore()
            core.setDataUsage(dataUsage)
            try device.run(core) { try device.advance(by: 3600) }
            return device.network.requests.count { $0.area?.radius == 250 }
        }
        #expect(try requestCount(.unrestricted) == 15)
        #expect(try requestCount(.minimal) == 4)
    }

    @Test("works while the app is not open", arguments: [true, false])
    func looksInBackground(looksAhead: Bool) throws {
        var other = aircraft("B738")
        other.start = .sanFrancisco
        let device = try TestDevice(sky: SimulatedSky(aircraft: [aircraft("B52"), other]))
        let core = device.makeCore()
        _ = try device.simulation.run { try await core.refresh(for: .alerts(looksAhead: looksAhead), timeout: 20) }
        #expect(core.expectedViews.value.contains { $0.track.type == "B52" } == looksAhead)
        #expect(device.positionRequestCount == 1)
        #expect(try device.areDatabasesClosed)
        #expect(device.errors.value == [])
    }
}
