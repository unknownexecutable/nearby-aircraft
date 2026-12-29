import Dispatch

/// Runs an actor on a dispatch queue, for work that blocks its thread.
///
/// `DispatchSerialQueue` does the same, but does not exist on Linux.
final class SerialQueueExecutor: SerialExecutor {
    private let queue: DispatchQueue

    init(_ label: String) { queue = DispatchQueue(label: label) }

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedSerialExecutor()) }
    }
}
