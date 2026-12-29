import Testing

@testable import NearbyAircraftCore

@Suite("Kinematics")
struct KinematicsTests {
    /// The kinematics of an aircraft that flew at 250 knots to the east at the beginning.
    private func kinematics(
        interval: Seconds = 5,
        heading: Degrees? = 90,
        speed: Knots = 250,
        startHeading: Degrees? = 90,
        startSpeed: Knots = 250,
        isHelicopter: Bool = false
    ) -> Kinematics? {
        Kinematics(
            from: Kinematics.Sample(timestamp: .zero, heading: startHeading, groundSpeed: startSpeed),
            to: Kinematics.Sample(timestamp: Timestamp(seconds: interval), heading: heading, groundSpeed: speed),
            isHelicopter: isHelicopter
        )
    }

    @Test("are the changes of the heading and the speed per second")
    func measuresChanges() throws {
        #expect(kinematics() == Kinematics(turnRate: 0, acceleration: 0))
        #expect(try abs(#require(kinematics(heading: 100)).turnRate - 2) < 0.01)
        #expect(
            try abs(#require(kinematics(heading: 350, startHeading: 5)).turnRate + 3) < 0.01,
            "To the left over north"
        )
        #expect(try (0.75...1).contains(#require(kinematics(speed: 255)?.acceleration)))
        #expect(try (-1 ... -0.75).contains(#require(kinematics(speed: 245)?.acceleration)))
    }

    @Test("count small changes less if they could be noise")
    func dampsNoise() throws {
        func turnRate(interval: Seconds, speed: Knots, isHelicopter: Bool = false) throws -> Double {
            let kinematics = kinematics(
                interval: interval,
                heading: 90 + interval,
                speed: speed,
                startSpeed: speed,
                isHelicopter: isHelicopter
            )
            return try #require(kinematics).turnRate
        }
        #expect(try turnRate(interval: 1, speed: 250) < turnRate(interval: 5, speed: 250))
        #expect(try turnRate(interval: 1, speed: 60) < turnRate(interval: 1, speed: 120), "Slower")
        #expect(try turnRate(interval: 1, speed: 120) < turnRate(interval: 1, speed: 140), "A light aircraft")
        #expect(
            try turnRate(interval: 1, speed: 100) < turnRate(interval: 1, speed: 100, isHelicopter: true),
            "Helicopters turn faster, so noise explains less."
        )
        let acceleration = try #require(kinematics(speed: 105, startSpeed: 100)?.acceleration)
        #expect(
            try acceleration < #require(kinematics(speed: 255)?.acceleration) / 2,
            "Gusts change low speeds more."
        )
    }

    @Test("count less over a longer interval, in which a turn may have ended")
    func countsOldChangesLess() throws {
        #expect(try abs(#require(kinematics(interval: 20, heading: 110)).turnRate - 1) < 0.01)
        #expect(try abs(#require(kinematics(interval: 40, heading: 130)).turnRate - 0.5) < 0.01)
        #expect(try abs(#require(kinematics(interval: 40, speed: 290)?.acceleration) - 0.5) < 0.01)
    }

    @Test("follow from the bank angle", arguments: [(25, 250, 2.03), (-25, 250, -2.03), (30, 480, 1.31), (0, 120, 0)])
    func usesBankAngle(rollAngle: Degrees, groundSpeed: Knots, expected: Double) throws {
        let sample = Kinematics.Sample(timestamp: .zero, groundSpeed: groundSpeed, rollAngle: rollAngle)
        #expect(try abs(#require(sample.turnRate) - expected) < 0.01)
    }

    @Test("are unknown without two suitable headings")
    func requiresHeadings() {
        #expect(kinematics(heading: nil) == nil)
        #expect(kinematics(startHeading: nil) == nil)
        #expect(kinematics(interval: 0.5) == nil)
        #expect(kinematics(interval: 90) == nil)
        #expect(kinematics(heading: 130) == nil, "No aircraft turns by 8 degrees per second at 250 knots.")
        #expect(kinematics(heading: 122) != nil)
    }

    @Test("limit the acceleration to what is possible in flight")
    func limitsAcceleration() {
        #expect(kinematics(speed: 290)?.acceleration == 2)
        #expect(kinematics(speed: 210)?.acceleration == -2)
    }

    @Test("continue the trend of a turn, but only over a few seconds")
    func extrapolates() {
        func turnRate(interval: Seconds) -> Double {
            Kinematics(turnRate: 2, acceleration: 1)
                .extrapolated(from: Kinematics(turnRate: 1, acceleration: 3), interval: interval).turnRate
        }
        #expect(turnRate(interval: 3) == 2.5)
        #expect(turnRate(interval: 5) == 2.5)
        #expect(turnRate(interval: 10) == 2.25)
        #expect(turnRate(interval: 15) == 2)
        #expect(turnRate(interval: 40) == 2)
    }

    @Test("let a turn fade")
    func fades() {
        let kinematics = Kinematics(turnRate: -3)
        #expect(kinematics.turn(after: 0) == 0)
        #expect(abs(kinematics.turn(after: 1) + 2.93) < 0.01)
        #expect(abs(kinematics.turn(after: 22) + 41.7) < 0.1)
        #expect(abs(kinematics.turn(after: 300) + 66) < 0.1)
    }
}
