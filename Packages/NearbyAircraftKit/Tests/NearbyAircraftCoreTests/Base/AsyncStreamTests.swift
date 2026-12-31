import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Stream of a sequence", .timeLimit(.minutes(1)))
struct AsyncStreamTests {
    /// Counts, and does not end when its task is cancelled.
    private struct StubbornCounter: AsyncSequence, AsyncIteratorProtocol {
        typealias Failure = Never
        let count: Locked<Int>

        mutating func next() async -> Int? {
            // A task of its own does not notice that the one of the reader is cancelled.
            await Task.detached { try? await Task.sleep(for: .milliseconds(10)) }.value
            return count.withLock {
                $0 += 1
                return $0
            }
        }

        func makeAsyncIterator() -> Self { self }
    }

    private struct TestError: Error {}

    @Test("contains the same as the sequence, and then ends")
    func copiesSequence() async {
        let numbers = AsyncStream { continuation in
            for number in 1...3 { continuation.yield(number) }
            continuation.finish()
        }
        var result: [Int] = []
        for await number in AsyncStream(from: { numbers }) { result.append(number) }
        #expect(result == [1, 2, 3])
    }

    @Test("ends when nobody waits for it any more, and leaves a sequence that goes on")
    func endsAtCancellation() async throws {
        let count = Locked(0)
        let hasBegun = AsyncCurrentValue(false)
        let reader = Task {
            for await _ in AsyncStream(from: { StubbornCounter(count: count) }) { hasBegun.sendIfChanged(true) }
        }
        for await value in hasBegun.values where value { break }
        reader.cancel()
        await reader.value
        let countAtEnd = count.value
        try await Task.sleep(for: .milliseconds(300))
        #expect(count.value <= countAtEnd + 1, "What it was already working on still arrives.")
    }

    @Test("reports the error with which the sequence ends")
    func reportsError() async {
        let errorCount = Locked(0)
        let stream = AsyncStream(
            from: {
                AsyncThrowingStream<Int, any Error> { continuation in
                    continuation.yield(1)
                    continuation.finish(throwing: TestError())
                }
            },
            onError: { _ in errorCount.withLock { $0 += 1 } }
        )
        var result: [Int] = []
        for await number in stream { result.append(number) }
        #expect(result == [1])
        #expect(errorCount.value == 1)
    }
}
