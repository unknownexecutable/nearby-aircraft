import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Beam in the hand of the user")
struct BeamTurnTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_001)
    private var turn = BeamTurn(at: start, maximumLead: 300)

    private func state(after seconds: Seconds) -> BeamTurn.State? {
        turn.state(at: Self.start.addingTimeInterval(seconds))
    }

    @Test("stays where the finger holds it, and winds the sky forward by a minute with every turn")
    mutating func winds() throws {
        let direction: Degrees = ScopeDisplay.beamDirection(at: Self.start)
        let held = try #require(state(after: 2))
        #expect(held.direction == direction)
        #expect(held.lead == 0)
        for _ in 0..<9 { turn.turn(by: 50) }
        let state = try #require(state(after: 3))
        #expect(abs(state.lead - 75) < 1e-9)
        #expect(abs(signedDegrees(state.direction - direction - 90)) < 1e-6)
    }

    @Test("reaches neither the past nor farther than the predictions")
    mutating func limits() {
        turn.turn(by: -400)
        #expect(turn.count == 0)
        turn.turn(by: 5000)
        #expect(turn.count == 5)
        #expect(turn.isAtEnd)
        #expect(BeamTurn(at: Self.start, count: 3, maximumLead: -10).count == 0)
    }

    @Test("stays where it is when the user takes it again while it runs back")
    mutating func isTakenAgain() throws {
        turn.turn(by: 1000)
        turn.letGo(at: Self.start + 1)
        let date = Self.start + 1.4
        let last = try #require(turn.state(at: date))
        var next = BeamTurn(at: date, count: last.count, direction: last.direction, maximumLead: 300)
        let state = try #require(next.state(at: date + 2))
        #expect(abs(signedDegrees(state.direction - last.direction)) < 1e-6)
        #expect(abs(state.count - last.count) < 1e-9)
        next.letGo(at: date + 2)
        let end = try #require(next.returnDate)
        let arrival = try #require(next.state(at: end - 0.001))
        #expect(abs(signedDegrees(arrival.direction - ScopeDisplay.beamDirection(at: end))) < 1)
    }

    @Test("runs back without a jump, to where the beam of the present is", arguments: [0.0, 0.4, 3.7])
    mutating func runsBack(turns: Double) throws {
        turn.turn(by: turns * 360)
        #expect(turn.returnDate == nil)
        turn.letGo(at: Self.start.addingTimeInterval(12.3))
        let duration = BeamTurn.returnDuration(afterTurns: turns)
        var last = try #require(state(after: 12.3))
        #expect(abs(last.count - turns) < 1e-9)
        for part in stride(from: 0.002, to: 1, by: 0.002) {
            let state = try #require(state(after: 12.3 + part * duration))
            #expect(state.count <= last.count)
            #expect(abs(signedDegrees(state.direction - last.direction)) < 10)
            last = state
        }
        let end = try #require(turn.returnDate)
        #expect(abs(end.timeIntervalSince(Self.start) - 12.3 - duration) < 1e-6)
        #expect(abs(signedDegrees(last.direction - ScopeDisplay.beamDirection(at: end))) < 1)
        #expect(turn.state(at: end.addingTimeInterval(0.001)) == nil)
    }

    @Test("does not turn any more after the user has let go of it")
    mutating func isReleased() {
        turn.turn(by: 360)
        turn.letGo(at: Self.start)
        turn.turn(by: 360)
        #expect(turn.count == 1)
    }

    @Test("is felt while it runs back, a tick for every sixth of a turn", arguments: [0.1, 1, 5])
    func ticks(turns: Double) {
        let times = HapticPattern.runBack(afterTurns: turns).events.map(\.time)
        #expect(times == times.sorted())
        #expect(times.first ?? -1 > 0)
        #expect(times.last == BeamTurn.returnDuration(afterTurns: turns))
    }
}
