import Testing
@testable import NamusKitAI

@Suite struct TextStreamTests {
    private enum Elsewhere: Error {
        case failed
    }

    private func stream(_ snapshots: [String], endingWith error: (any Error)? = nil) -> TextStream {
        let (base, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        for snapshot in snapshots {
            continuation.yield(snapshot)
        }
        continuation.finish(throwing: error)
        return TextStream(base)
    }

    /// Snapshots arrive in order, and collecting gives the last: the complete response.
    @Test func snapshotsArriveInOrderAndTheLastIsTheResponse() async throws {
        var seen: [String] = []
        for try await snapshot in stream(["Good", "Good morning", "Good morning!"]) {
            seen.append(snapshot)
        }
        #expect(seen == ["Good", "Good morning", "Good morning!"])
        #expect(try await stream(["Good", "Good morning"]).collect() == "Good morning")
    }

    /// A response with no text collects as an empty string.
    @Test func anEmptyResponseCollectsAsEmptyText() async throws {
        #expect(try await stream([]).collect() == "")
    }

    /// The kit's errors arrive as they are; a cancellation is a cancellation, and anything else a generation failure.
    @Test func errorsArriveAsTheKitsErrors() async {
        await #expect(throws: AIError.guardrailViolation) {
            try await stream(["Partial"], endingWith: AIError.guardrailViolation).collect()
        }
        await #expect(throws: AIError.cancelled) {
            try await stream([], endingWith: CancellationError()).collect()
        }
        await #expect(throws: AIError.generationFailed) {
            try await stream(["Partial"], endingWith: Elsewhere.failed).collect()
        }
    }

    /// When the task reading a stream is cancelled, reading throws instead of ending as if the response were done.
    @Test func aCancelledReaderIsToldSo() async {
        let (base, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        continuation.yield("Partial")
        let reading = Task {
            var iterator = TextStream(base).makeAsyncIterator()
            let first = try await iterator.next()
            #expect(first == "Partial")
            withUnsafeCurrentTask { $0?.cancel() }
            return try await iterator.next()
        }
        await #expect(throws: AIError.cancelled) {
            try await reading.value
        }
        withExtendedLifetime(continuation) {}
    }
}
