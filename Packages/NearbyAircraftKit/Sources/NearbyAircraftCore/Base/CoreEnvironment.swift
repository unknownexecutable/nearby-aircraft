import Foundation

/// What the engine needs from its surroundings. A simulation replaces it and then controls every step.
public struct CoreEnvironment: Sendable {
    public let clock: CoreClock
    package let timeZone: TimeZone
    /// Where tasks run, or `nil` for the shared pool of Swift.
    package let executor: (any TaskExecutor & SerialExecutor)?
    /// Receives the errors that the engine handles by itself. The messages contain no personal data.
    package let logError: @Sendable (_ message: String) -> Void

    /// The environment of the device.
    public init(logError: @escaping @Sendable (_ message: String) -> Void = { _ in }) {
        self.init(clock: SystemClock(), timeZone: .autoupdatingCurrent, logError: logError)
    }

    package init(
        clock: any DeviceClock,
        timeZone: TimeZone,
        executor: (any TaskExecutor & SerialExecutor)? = nil,
        logError: @escaping @Sendable (_ message: String) -> Void = { _ in }
    ) {
        self.clock = CoreClock(clock)
        self.timeZone = timeZone
        self.executor = executor
        self.logError = logError
    }

    @discardableResult
    package func startTask(_ operation: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        Task.detached(executorPreference: executor, operation: operation)
    }

    /// Cancels an operation that takes too long.
    ///
    /// - Throws: ``TimeoutError``, or the error of the operation.
    public func withTimeout<Value: Sendable>(
        _ duration: Seconds,
        _ operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { [clock] group in
            group.addTask(operation: operation)
            group.addTask {
                try await clock.sleep(for: duration)
                throw TimeoutError()
            }
            defer { group.cancelAll() }
            guard let value = try await group.next() else { throw CancellationError() }
            return value
        }
    }
}

struct TimeoutError: Error {}

extension CoreEnvironment {
    /// Returns a stream of the values that an operation passes to `send`. A slow reader receives only the latest one.
    ///
    /// The operation is cancelled when nobody reads the stream any more.
    func stream<Value: Sendable>(
        of type: Value.Type,
        _ operation: @escaping @Sendable (_ send: @escaping @Sendable (Value) -> Void) async -> Void
    ) -> AsyncStream<Value> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = startTask {
                await operation { continuation.yield($0) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Waits until one of two values has a revision after the given one, but not longer than a timeout.
    func waitForChange<A, B>(
        of first: AsyncCurrentValue<A>,
        after firstNumber: Int,
        or second: AsyncCurrentValue<B>,
        after secondNumber: Int,
        timeout: Seconds = 3600
    ) async {
        await withTaskGroup(of: Void.self) { [clock] group in
            group.addTask { _ = await first.next(after: firstNumber) }
            group.addTask { await second.waitForChange(after: secondNumber, timeout: timeout, clock) }
            await group.next()
            group.cancelAll()
        }
    }
}

extension AsyncCurrentValue {
    /// Waits for a revision after the given one, but not longer than a timeout.
    func waitForChange(after number: Int, timeout: Seconds, _ clock: CoreClock) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { _ = await self.next(after: number) }
            // The only possible error is the cancellation, when there has been a change.
            group.addTask { try? await clock.sleep(for: timeout) }
            await group.next()
            group.cancelAll()
        }
    }
}
