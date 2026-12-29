import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Async current value")
struct AsyncCurrentValueTests {
    private let simulation = Simulation()

    @Test("starts with the current value and skips what a slow observer has missed")
    func skipsIntermediateValues() throws {
        let value = AsyncCurrentValue(0)
        let environment = simulation.environment
        let received = Locked<[Int]>([])
        try simulation.run {
            let observer = environment.startTask {
                for await number in value.values {
                    received.withLock { $0.append(number) }
                    // Fails only when the test is over.
                    try? await environment.clock.sleep(for: 10)
                }
            }
            for number in 1...25 {
                try await environment.clock.sleep(for: 1)
                value.send(number)
            }
            try await environment.clock.sleep(for: 20)
            observer.cancel()
            await observer.value
        }
        #expect(received.value.first == 0)
        #expect(received.value.last == 25)
        #expect(received.value.count < 6)
        #expect(received.value == received.value.sorted())
    }

    @Test("releases a waiting task when it is cancelled")
    func endsWaiting() throws {
        let value = AsyncCurrentValue("a")
        let environment = simulation.environment
        try simulation.run {
            let task = environment.startTask {
                #expect(await value.next(after: 0) == nil)
            }
            try await environment.clock.sleep(for: 1)
            task.cancel()
            await task.value
        }
    }

    @Test("reports a change once if the value stays the same")
    func sendsOnlyChanges() {
        let value = AsyncCurrentValue(1)
        value.sendIfChanged(1)
        #expect(value.revision.number == 0)
        value.sendIfChanged(2)
        #expect(value.revision.number == 1)
        #expect(value.value == 2)
    }
}
