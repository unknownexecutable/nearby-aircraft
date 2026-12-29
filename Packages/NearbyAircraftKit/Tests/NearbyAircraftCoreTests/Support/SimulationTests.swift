import NearbyAircraftTestKit
import Synchronization
import Testing

@testable import NearbyAircraftCore

@MainActor
private final class Counter {
    private(set) var value = 0

    /// Counts once per second.
    func run(_ clock: CoreClock) async {
        while (try? await clock.sleep(for: 1)) != nil {
            MainActor.preconditionIsolated()
            value += 1
        }
    }
}

private actor Backend {
    func double(_ value: Int) -> Int { value * 2 }
}

@Suite("Simulation")
@MainActor
struct SimulationTests {
    private let simulation = Simulation()

    /// If this fails after an update of Swift, its runtime has lost the hook, and the tests of the app are skipped.
    @Test("executes the code of the main actor, too")
    func simulatesMainActor() throws {
        let environment = simulation.environment
        let counter = try simulation.run { @MainActor in
            let counter = Counter()
            environment.startTask { await counter.run(environment.clock) }
            return counter
        }
        #expect(counter.value == 0)
        try simulation.advance(by: 3600)
        // Every job takes a moment, too.
        #expect((3500...3600).contains(counter.value))
        let doubled = try simulation.run { await Backend().double(counter.value) }
        #expect(doubled == 2 * counter.value)
    }

    @Test("has the same result for the same seed")
    func isReproducible() throws {
        func order(seed: UInt64) throws -> [Int] {
            let simulation = Simulation(seed: seed)
            let order = Locked<[Int]>([])
            try simulation.run {
                await withTaskGroup(of: Void.self) { group in
                    for index in 0..<20 {
                        group.addTask {
                            if index.isMultiple(of: 2) {
                                await MainActor.run { order.withLock { $0.append(index) } }
                            } else {
                                order.withLock { $0.append(index) }
                            }
                        }
                    }
                }
            }
            return order.value
        }
        #expect(try order(seed: 1) == order(seed: 1))
        #expect(try order(seed: 1) != order(seed: 2))
        #expect(try order(seed: 1).sorted() == Array(0..<20))
    }

    @Test("notices when all tasks are waiting forever")
    func detectsDeadlock() {
        #expect(throws: Simulation.DeadlockError.self) {
            try simulation.run { _ = await AsyncCurrentValue(0).next(after: 5) }
        }
    }
}
