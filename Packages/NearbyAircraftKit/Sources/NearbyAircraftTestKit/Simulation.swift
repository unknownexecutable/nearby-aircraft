import Foundation
import NearbyAircraftCore

/// Runs asynchronous code on a single thread, with a clock that only advances when all tasks are waiting. This includes the code
/// of the main actor.
///
/// A simulated day takes seconds. The seed determines the order of the tasks, so a failure can be repeated, and many seeds
/// find the mistakes that a real device shows once a month.
package final class Simulation: Sendable {
    /// All tasks are waiting for something that can never happen.
    package struct DeadlockError: Error {}
    /// A loop probably never waits.
    package struct JobLimitError: Error {}

    package let clock: SimulatedClock
    package let environment: CoreEnvironment
    private let executor: SimulatedExecutor

    /// Whether the code of the main actor runs in simulations, too. This depends on the version of the Swift runtime.
    package static let executesMainActor: Bool = {
        let thread = ObjectIdentifier(Thread.current)
        let isExecuted = try? Simulation().run { await MainActor.run { ObjectIdentifier(Thread.current) == thread } }
        return isExecuted ?? false
    }()

    /// - Parameter start: The default is noon in California on December 26, 2026.
    package convenience init(seed: UInt64 = 1, start: Date = Date(timeIntervalSince1970: 1_798_315_200)) {
        self.init(SimulatedClock(start: start), SimulatedExecutor(seed: seed))
    }

    private init(_ clock: SimulatedClock, _ executor: SimulatedExecutor) {
        self.clock = clock
        self.executor = executor
        environment = CoreEnvironment(clock: clock, timeZone: .losAngeles, executor: executor)
    }

    /// Ends all tasks as if iOS had terminated the process. They never run again, not even to clean up.
    package func killAllTasks() {
        executor.removeAllJobs()
        clock.killAllSleepers()
    }

    /// Runs an operation and everything that it causes.
    package func run<Value: Sendable>(
        maximumJobCount: Int = 5_000_000,
        _ operation: @escaping @Sendable () async throws -> Value
    ) throws -> Value {
        let result = Locked<Result<Value, any Error>?>(nil)
        let task = Task(executorPreference: executor) {
            do {
                let value = try await operation()
                result.withLock { $0 = .success(value) }
            } catch {
                result.withLock { $0 = .failure(error) }
            }
        }
        return try SimulatedMainActor.withExecutor(executor.main) {
            var jobCount = 0
            while true {
                if let result = result.value { return try result.get() }
                guard jobCount < maximumJobCount else {
                    task.cancel()
                    throw JobLimitError()
                }
                jobCount += 1
                if let duration = executor.executeNextJob() {
                    clock.advance(by: duration)
                } else if !clock.wakeNextSleeper() {
                    task.cancel()
                    throw DeadlockError()
                }
            }
        }
    }

    /// Lets time pass, together with everything that happens in it.
    package func advance(by duration: Seconds) throws {
        try run(maximumJobCount: 1_000_000 + Int(duration) * 1000) { [clock] in try await clock.sleep(for: duration) }
    }
}

extension TimeZone {
    package static let losAngeles = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
}

/// Stands still until the simulation advances it.
package final class SimulatedClock: DeviceClock {
    private struct Sleeper: Sendable {
        let wakeUpTime: Seconds
        let id: Int
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State: Sendable {
        var uptime: Seconds = 5000
        var bootDate: Date
        var error: Seconds = 0
        var correctionCount = 0
        var sleepers: [Sleeper] = []
        /// They are kept because Swift complains about a continuation that is released without having been resumed.
        var killedSleepers: [Sleeper] = []
        var lastID = 0
    }

    private let state: Locked<State>

    package init(start: Date) { state = Locked(State(bootDate: start - 5000)) }

    package var uptime: Seconds { state.withLock { $0.uptime } }
    package var date: Date { state.withLock { $0.bootDate + $0.uptime + $0.error } }

    /// The time that the servers use, whatever the device displays.
    package var trueDate: Date { state.withLock { $0.bootDate + $0.uptime } }

    /// The number of tasks that wait for a later time.
    package var sleeperCount: Int { state.withLock { $0.sleepers.count } }

    /// How far the clock of the device is ahead.
    package var error: Seconds {
        get { state.withLock { $0.error } }
        set {
            state.withLock { state in
                if state.error != newValue { state.correctionCount += 1 }
                state.error = newValue
            }
        }
    }

    /// How often the user has set the clock.
    package var correctionCount: Int { state.withLock { $0.correctionCount } }

    package func sleep(for duration: Seconds) async throws {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let isSleeping = state.withLock { state in
                    guard !Task.isCancelled else { return false }
                    let wakeUpTime = state.uptime + max(0, duration)
                    state.sleepers.append(Sleeper(wakeUpTime: wakeUpTime, id: id, continuation: continuation))
                    return true
                }
                if !isSleeping { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let sleeper = state.withLock { state in
                state.sleepers.firstIndex { $0.id == id }.map { state.sleepers.remove(at: $0) }
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Advances to the time at which the next task wakes up. Returns `false` if no task is sleeping.
    fileprivate func wakeNextSleeper() -> Bool {
        let sleeper = state.withLock { state -> Sleeper? in
            let next = state.sleepers.indices.min { left, right in
                let (left, right) = (state.sleepers[left], state.sleepers[right])
                return (left.wakeUpTime, left.id) < (right.wakeUpTime, right.id)
            }
            guard let next else { return nil }
            let sleeper = state.sleepers.remove(at: next)
            state.uptime = max(state.uptime, sleeper.wakeUpTime)
            return sleeper
        }
        sleeper?.continuation.resume()
        return sleeper != nil
    }

    fileprivate func killAllSleepers() {
        state.withLock { state in
            state.killedSleepers += state.sleepers
            state.sleepers = []
        }
    }

    /// Lets time pass without anything happening, as while the app is suspended.
    package func advance(by duration: Seconds) { state.withLock { $0.uptime += duration } }
}

/// Executes the waiting jobs one by one, in random order.
private final class SimulatedExecutor: TaskExecutor, SerialExecutor {
    private struct Job: Sendable {
        let job: UnownedJob
        let isOnMainActor: Bool
    }

    private struct State: Sendable {
        var jobs: [Job] = []
        var random: SeededGenerator
    }

    let main: SimulatedMainActor.Executor
    private let state: Locked<State>

    init(seed: UInt64) {
        let state = Locked(State(random: SeededGenerator(seed: seed)))
        self.state = state
        main = SimulatedMainActor.Executor { job in
            state.withLock { $0.jobs.append(Job(job: job, isOnMainActor: true)) }
        }
    }

    func enqueue(_ job: consuming ExecutorJob) {
        let job = Job(job: UnownedJob(job), isOnMainActor: false)
        state.withLock { $0.jobs.append(job) }
    }

    func removeAllJobs() { state.withLock { $0.jobs = [] } }

    // Everything runs on the thread of the simulation.
    func checkIsolated() {}

    /// Returns the simulated duration of the job, or `nil` if none is waiting.
    func executeNextJob() -> Seconds? {
        let next = state.withLock { state -> (job: Job, duration: Seconds)? in
            guard let index = state.jobs.indices.randomElement(using: &state.random) else { return nil }
            // Two readings of a clock never agree, as on a real device.
            return (state.jobs.remove(at: index), Double.random(in: 0...0.001, using: &state.random))
        }
        guard let next else { return nil }
        let executor = next.job.isOnMainActor ? main.asUnownedSerialExecutor() : asUnownedSerialExecutor()
        next.job.job.runSynchronously(isolatedTo: executor, taskExecutor: asUnownedTaskExecutor())
        return next.duration
    }
}
