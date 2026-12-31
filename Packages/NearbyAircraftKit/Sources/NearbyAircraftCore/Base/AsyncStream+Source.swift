extension AsyncStream where Element: Sendable {
    /// Contains what another sequence contains, and ends when the task that reads it is cancelled.
    ///
    /// iOS does not promise the second for its own sequences. The app would then never notice that the user has left it.
    ///
    /// - Parameter onError: Is called if the sequence ends with an error.
    public init<Source: AsyncSequence>(
        from makeSource: @escaping @MainActor @Sendable () -> Source,
        onError: @escaping @Sendable (any Error) -> Void
    ) where Source.Element == Element {
        self.init { continuation in
            let task = Task { @MainActor in
                do {
                    for try await element in makeSource() {
                        // The sequence goes on although nobody is interested any more.
                        if case .terminated = continuation.yield(element) { break }
                    }
                } catch {
                    // Some sequences end with an error when they are cancelled.
                    if !Task.isCancelled { onError(error) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Contains what another sequence contains, and ends when the task that reads it is cancelled.
    public init<Source: AsyncSequence>(
        from makeSource: @escaping @MainActor @Sendable () -> Source
    ) where Source.Element == Element, Source.Failure == Never {
        self.init(from: makeSource) { _ in }
    }
}
