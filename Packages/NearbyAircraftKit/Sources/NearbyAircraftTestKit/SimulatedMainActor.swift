import Foundation

/// Lets a simulation execute the code of the main actor, on the thread that runs the simulation.
///
/// Swift has no official way to replace the executor of the main actor for a test. Its runtime calls this hook whenever it needs
/// that executor, and other test libraries use hooks of the same kind.
enum SimulatedMainActor {
    private typealias Original = @convention(thin) () -> UnownedSerialExecutor
    private typealias Hook = @convention(thin) (Original) -> UnownedSerialExecutor

    /// The simulation that is running on the current thread. Others can run on other threads at the same time.
    private static let currentKey: pthread_key_t = {
        var key = pthread_key_t()
        pthread_key_create(&key, nil)
        return key
    }()

    /// Whether the runtime has the hook. It is not part of the official interface, so a later version can be without it.
    private static let isInstalled: Bool = {
        guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "swift_task_getMainExecutor_hook") else { return false }
        symbol.assumingMemoryBound(to: Hook?.self).pointee = { original in
            guard let current = pthread_getspecific(currentKey) else { return original() }
            return Unmanaged<Executor>.fromOpaque(current).takeUnretainedValue().asUnownedSerialExecutor()
        }
        return true
    }()

    /// Replaces the executor of the main actor on this thread while `body` runs.
    static func withExecutor<Result>(_ executor: Executor, _ body: () throws -> Result) rethrows -> Result {
        guard isInstalled else { return try body() }
        let previous = pthread_getspecific(currentKey)
        pthread_setspecific(currentKey, Unmanaged.passUnretained(executor).toOpaque())
        defer { pthread_setspecific(currentKey, previous) }
        return try body()
    }

    final class Executor: SerialExecutor {
        private let onEnqueue: @Sendable (UnownedJob) -> Void

        init(onEnqueue: @escaping @Sendable (UnownedJob) -> Void) { self.onEnqueue = onEnqueue }

        func enqueue(_ job: consuming ExecutorJob) { onEnqueue(UnownedJob(job)) }

        func checkIsolated() {}
    }
}
