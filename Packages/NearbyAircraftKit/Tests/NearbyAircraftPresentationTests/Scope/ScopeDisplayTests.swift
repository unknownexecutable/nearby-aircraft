import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Scope display")
struct ScopeDisplayTests {
    /// At this time, the beam points to the north.
    private let start = Date(timeIntervalSinceReferenceDate: 4.8 * 200_000_000)
    private var display = ScopeDisplay()

    /// - Parameter aircraft: Their positions relative to San Francisco.
    private func scene(_ aircraft: [(x: Double, y: Double, altitude: Altitude)]) -> SkyScene {
        let projection = LocalProjection(center: .sanFrancisco)
        let reports = aircraft.enumerated().map { index, aircraft in
            PositionReport.test(
                AircraftAddress(rawValue: UInt32(index + 1)),
                at: projection.coordinate(of: LocalPoint(x: aircraft.x, y: aircraft.y))
            ) { $0.altitude = aircraft.altitude }
        }
        let area = CoverageArea(center: .sanFrancisco, radius: 50)
        return SkyScene(of: TrackSnapshot(of: reports), in: area, at: .zero, includesGroundTraffic: true)
    }

    private mutating func advance(to seconds: Seconds, in scene: SkyScene) {
        display.advance(to: Timestamp(seconds: seconds), date: start.addingTimeInterval(seconds), in: scene)
    }

    @Test("turns clockwise from north, at the same time on every device")
    func turns() {
        for (part, direction) in [(0.0, 0.0), (0.25, 90), (0.5, 180), (0.75, 270)] {
            let date = start.addingTimeInterval(part * ScopeDisplay.turnDuration)
            #expect(abs(ScopeDisplay.beamDirection(at: date) - direction) < 0.001)
        }
    }

    @Test("shows an aircraft when the beam meets it, where it is at that moment")
    mutating func showsEcho() throws {
        // East, south and west of the user, flying east at 400 knots.
        let scene = scene([(20, 0, .feet(5000)), (0, -20, .feet(5000)), (-20, 0, .feet(5000))])
        advance(to: 0, in: scene)
        for seconds in stride(from: 0.05, to: 4.8, by: 0.1) {
            advance(to: seconds, in: scene)
            let expectedCount = [1.2, 2.4, 3.6].count { $0 < seconds }
            #expect(display.echoes.count == expectedCount, "after \(seconds) seconds")
        }
        let echo = try #require(display.echoes.first)
        #expect(echo.track.address.rawValue == 1)
        #expect(abs(echo.time.seconds - 1.2) < 0.01)
        #expect(abs(echo.position.x - (20 + 400 * 1.2 / 3600)) < 0.01)
        #expect(abs(echo.course[3].x - echo.position.x - 400.0 * 30 / 3600) < 0.01)
    }

    @Test("does not change when the user takes the beam")
    mutating func beamIsTaken() throws {
        let scene = scene([(20, 4, .feet(5000)), (3, -20, .feet(5000)), (-20, 8, .feet(5000)), (-9, -9, .feet(5000))])
        for seconds in stride(from: 0, to: 9.6, by: 0.1) { advance(to: seconds, in: scene) }
        let date = start.addingTimeInterval(9.5)
        let state = try #require(BeamTurn(at: date, maximumLead: 300).state(at: date))
        let taken = ScopeDisplay(at: Timestamp(seconds: 9.5), after: state, in: scene)
        #expect(taken.latestEchoes.count == 4)
        for (address, echo) in display.latestEchoes {
            let other = try #require(taken.latestEchoes[address])
            #expect(abs(other.time - echo.time) < 0.02)
            #expect(other.position.distance(to: echo.position) < 0.01)
        }
    }

    @Test("shows where the aircraft will be when the user turns the beam")
    func looksAhead() throws {
        // Flying east at 400 knots, which is 6.7 miles a minute.
        let scene = scene([(-20, 5, .feet(5000))])
        var turn = BeamTurn(at: start, maximumLead: 300)
        turn.turn(by: 3 * 360 + 40)
        let state = try #require(turn.state(at: start))
        let display = ScopeDisplay(at: Timestamp(seconds: state.lead), after: state, in: scene)
        let echo = try #require(display.latestEchoes.values.first)
        // Three minutes later, it is north of the user, where the beam has just been.
        #expect(abs(echo.position.x) < 0.5)
        #expect(display.echoes.count == 5)
        // From one turn to the next, it is a minute.
        let xs = display.echoes.map(\.position.x)
        #expect(xs == xs.sorted())
        #expect(xs[4] - xs[3] > 4)
        #expect(xs[1] - xs[0] < 1)
    }

    @Test("shows the same echoes, however often it is drawn", arguments: [0.004, 0.0167, 0.1, 1, 4.7])
    mutating func doesNotDependOnFrameRate(interval: Seconds) {
        var random = SeededGenerator(seed: 5)
        let aircraft = (0..<40).map { _ in
            (
                Double.random(in: -30...30, using: &random), Double.random(in: -30...30, using: &random),
                Altitude.feet(9000)
            )
        }
        let scene = scene(aircraft)
        for time in stride(from: 0, to: 4 * ScopeDisplay.turnDuration + interval, by: interval) {
            advance(to: time, in: scene)
        }
        let times = Dictionary(grouping: display.echoes.filter { $0.time.seconds < 4 * 4.8 }, by: \.track.address)
        #expect(times.count == 40)
        for echoes in times.values {
            // An aircraft that flies with the beam can be met once less.
            #expect((3...5).contains(echoes.count))
            for (first, second) in zip(echoes, echoes.dropFirst()) {
                #expect(abs(second.time - first.time - ScopeDisplay.turnDuration) < 0.8)
            }
        }
    }

    @Test("only shows what is above the horizon")
    mutating func hidesDistantAircraft() {
        // An antenna 40 feet above the ground sees an altitude of 100 feet for 1.23 · (√40 + √100) = 20 miles.
        let scene = scene([
            (18, 0, .feet(100)), (22, 0, .feet(100)), (22, 0, .feet(2000)), (5, 0, .ground), (22, 0, .unknown),
        ])
        for time in stride(from: 0, through: 5, by: 0.1) { advance(to: time, in: scene) }
        #expect(Set(display.echoes.map(\.track.address.rawValue)) == [1, 3, 5])
        #expect(Set(display.hiddenAircraft.map(\.rawValue)) == [2, 4])
    }

    @Test("loses an echo after ten turns")
    mutating func fades() {
        let scene = scene([(20, 0, .feet(5000))])
        for time in stride(from: 0, through: 100, by: 0.5) { advance(to: time, in: scene) }
        #expect((9...10).contains(display.echoes.count))
        #expect(display.echoes.allSatisfy { $0.time.seconds > 100 - 10 * 4.8 })
        #expect(display.latestEchoes.count == 1)
    }

    @Test("shows only the last turn after a pause")
    mutating func continuesAfterPause() {
        let scene = scene([(20, 0, .feet(5000))])
        advance(to: 0, in: scene)
        advance(to: 120, in: scene)
        #expect(display.echoes.map(\.track.address.rawValue) == [1])
        #expect(display.echoes.allSatisfy { $0.time.seconds > 120 - 4.8 })
    }

    @Test("begins again when the user sets the clock back")
    mutating func survivesNewTime() {
        let scene = scene([(20, 0, .feet(5000))])
        for time in stride(from: 100.0, through: 110, by: 0.5) { advance(to: time, in: scene) }
        #expect(!display.echoes.isEmpty)
        for time in stride(from: 0.0, through: 10, by: 0.5) { advance(to: time, in: scene) }
        #expect(!display.echoes.isEmpty)
        #expect(display.echoes.allSatisfy { $0.time.seconds <= 10 })
    }

    @Test("ignores a frame that arrives too late")
    mutating func ignoresLateFrame() {
        let scene = scene([(20, 0, .feet(5000))])
        for time in [0, 2, 1, 2.1] { advance(to: time, in: scene) }
        #expect(display.echoes.count == 1)
    }
}
