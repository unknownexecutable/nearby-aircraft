import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Core environment")
struct CoreEnvironmentTests {
    private struct TestError: Error {}

    private let simulation = Simulation()

    @Test("returns the result or the error of an operation that ends in time")
    func returnsResult() throws {
        let environment = simulation.environment
        try simulation.run {
            let result = try await environment.withTimeout(5) { 42 }
            #expect(result == 42)
            await #expect(throws: TestError.self) { try await environment.withTimeout(5) { throw TestError() } }
        }
    }

    @Test("cancels an operation that takes too long")
    func endsOperation() throws {
        let environment = simulation.environment
        try simulation.run {
            let start = environment.clock.now
            await #expect(throws: TimeoutError.self) {
                try await environment.withTimeout(5) { try await environment.clock.sleep(for: 60) }
            }
            #expect(abs(environment.clock.now - start - 5) < 0.1)
        }
    }

    @Test("waits for a change until the timeout")
    func waitsForChange() throws {
        let environment = simulation.environment
        let clock = environment.clock
        let value = AsyncCurrentValue(0)
        try simulation.run {
            let start = clock.now
            await value.waitForChange(after: 0, timeout: 3, clock)
            #expect(abs(clock.now - start - 3) < 0.1)

            let task = environment.startTask {
                // Fails only when the test is over.
                try? await clock.sleep(for: 1)
                value.send(1)
            }
            await value.waitForChange(after: 0, timeout: 3, clock)
            #expect(abs(clock.now - start - 4) < 0.1)
            await task.value
        }
    }
}

@Suite("Core clock")
struct CoreClockTests {
    @Test("sleeps at least as long as requested")
    func sleeps() async throws {
        let clock = CoreClock()
        let start = clock.now
        try await clock.sleep(for: 0.02)
        #expect(clock.now - start >= 0.02)
    }

    @Test("is not affected when the user changes the time of the device")
    func ignoresClockChanges() {
        let device = SimulatedClock(start: Date(timeIntervalSince1970: 1_798_315_200))
        let clock = CoreClock(device)
        let start = clock.now
        device.error = 3600
        device.advance(by: 10)
        #expect(abs(clock.now - start - 10) < 1e-6)
        #expect(clock.date.timeIntervalSince1970 == 1_798_318_810)
        #expect(abs(clock.date(of: clock.now).timeIntervalSince(clock.date)) < 1e-6)
        #expect(abs(clock.timestamp(of: clock.date) - clock.now) < 1e-6)
    }
}
