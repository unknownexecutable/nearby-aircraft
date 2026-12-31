import Synchronization

/// The latest value of something that changes. Several tasks can observe it, and a slow one skips values.
package final class AsyncCurrentValue<Value: Sendable>: Sendable {
    struct Revision: Sendable {
        /// Increases with every new value.
        let number: Int
        let value: Value
    }

    private struct State {
        var revision: Revision
        var waiters: [Int: CheckedContinuation<Revision?, Never>] = [:]
        var lastWaiter = 0
    }

    private let state: Mutex<State>

    package init(_ value: Value) { state = Mutex(State(revision: Revision(number: 0, value: value))) }

    package var value: Value { revision.value }
    var revision: Revision { state.withLock { $0.revision } }

    // MARK: Changing

    package func send(_ value: Value) { update { $0 = value } }

    func update(_ change: (inout Value) -> Void) {
        replaceValue { value in
            change(&value)
            return true
        }
    }

    /// - Parameter change: Returns whether there is a new value.
    private func replaceValue(_ change: (inout Value) -> Bool) {
        let (old, new, waiters) = state.withLock { state in
            let old = state.revision
            var value = old.value
            guard change(&value) else { return (old, old, [:] as [Int: CheckedContinuation<Revision?, Never>]) }
            state.revision = Revision(number: old.number + 1, value: value)
            defer { state.waiters = [:] }
            return (old, state.revision, state.waiters)
        }
        // Always in the same order, so that a simulation can be repeated.
        for (_, waiter) in waiters.sorted(by: { $0.key < $1.key }) { waiter.resume(returning: new) }
        // Releasing thousands of aircraft takes a while. It happens here, and not while the lock is held.
        withExtendedLifetime(old) {}
    }

    // MARK: Observing

    /// Waits for a revision after the given one.
    ///
    /// - Returns: The latest revision, or `nil` if the task is cancelled.
    func next(after number: Int) async -> Revision? {
        let id = state.withLock { state in
            state.lastWaiter += 1
            return state.lastWaiter
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let isWaiting = state.withLock { state in
                    // The cancellation handler takes the same lock, so a cancellation is noticed either here or there.
                    guard state.revision.number <= number, !Task.isCancelled else { return false }
                    state.waiters[id] = continuation
                    return true
                }
                if !isWaiting { continuation.resume(returning: Task.isCancelled ? nil : revision) }
            }
        } onCancel: {
            state.withLock { $0.waiters.removeValue(forKey: id) }?.resume(returning: nil)
        }
    }
}

extension AsyncCurrentValue where Value: Equatable {
    func sendIfChanged(_ value: Value) { updateIfChanged { $0 = value } }

    func updateIfChanged(_ change: (inout Value) -> Void) {
        replaceValue { value in
            let old = value
            change(&value)
            return value != old
        }
    }
}

extension AsyncCurrentValue {
    /// The current value, followed by the new ones.
    package var values: Values { Values(source: self) }

    package struct Values: AsyncSequence, Sendable {
        fileprivate let source: AsyncCurrentValue

        package struct Iterator: AsyncIteratorProtocol {
            fileprivate let source: AsyncCurrentValue
            private var lastNumber = -1

            fileprivate init(_ source: AsyncCurrentValue) { self.source = source }

            package mutating func next() async -> Value? {
                guard let revision = await source.next(after: lastNumber) else { return nil }
                lastNumber = revision.number
                return revision.value
            }
        }

        package func makeAsyncIterator() -> Iterator { Iterator(source) }
    }
}
