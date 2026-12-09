import Testing
@testable import NamusKitAI

@Suite(.timeLimit(.minutes(1)))
struct TextStreamTests {
    /// A stream that yields `snapshots` as fast as it can, then ends with `error` if there is one.
    private func stream(_ snapshots: [String], endingWith error: (any Error & Sendable)? = nil) -> TextStream {
        TextStream { yield in
            for snapshot in snapshots {
                yield(snapshot)
            }
            if let error {
                throw error
            }
        }
    }

    /// A reader that keeps up gets every snapshot, in order.
    @Test func aReaderThatKeepsUpGetsEverySnapshotInOrder() async throws {
        let (reads, reading) = AsyncStream<Void>.makeStream()
        let stream = TextStream { yield in
            var readsSoFar = reads.makeAsyncIterator()
            for snapshot in ["Good", "Good morning", "Good morning!"] {
                yield(snapshot)
                _ = await readsSoFar.next()
            }
        }
        var seen: [String] = []
        for try await snapshot in stream {
            seen.append(snapshot)
            reading.yield()
        }
        #expect(seen == ["Good", "Good morning", "Good morning!"])
    }

    /// A reader that falls behind skips to the newest snapshot.
    @Test func aReaderThatFallsBehindGetsTheNewestSnapshot() async throws {
        let (written, writing) = AsyncStream<Void>.makeStream()
        let (finish, finishing) = AsyncStream<Void>.makeStream()
        let stream = TextStream { yield in
            for snapshot in ["Good", "Good morning", "Good morning!"] {
                yield(snapshot)
            }
            writing.yield()
            for await _ in finish {
                break
            }
        }
        let first = Task {
            try await stream.collect()
        }
        for await _ in written {
            break
        }
        var late = stream.makeAsyncIterator()
        #expect(try await late.next() == "Good morning!")
        finishing.yield()
        #expect(try await late.next() == nil)
        #expect(try await first.value == "Good morning!")
    }

    /// Reading a stream again gives the same response, without writing it again.
    @Test func readingAgainGivesTheSameResponseWithoutWritingAgain() async throws {
        let writes = Counter()
        let stream = TextStream { yield in
            writes.increment()
            yield("Hi")
            yield("Hi there")
        }
        #expect(try await stream.collect() == "Hi there")
        #expect(try await stream.collect() == "Hi there")
        #expect(writes.value == 1)
    }

    /// Several tasks can read a stream at once; each gets the whole response, which is written once.
    @Test func severalTasksCanReadAtOnce() async throws {
        let writes = Counter()
        let stream = TextStream { yield in
            writes.increment()
            yield("One")
            yield("One two")
        }
        async let first = stream.collect()
        async let second = stream.collect()
        #expect(try await [first, second] == ["One two", "One two"])
        #expect(writes.value == 1)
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
            try await stream(["Partial"], endingWith: FixtureError.offline).collect()
        }
    }

    /// When the task reading a stream is cancelled, the writer stops, and reading throws once it has.
    @Test func cancellingAReaderStopsTheWriterFirst() async {
        let (started, starting) = AsyncStream<Void>.makeStream()
        let writerStopped = Flag()
        let stream = TextStream { yield in
            yield("Partial")
            starting.yield()
            await waitUntilCancelled()
            writerStopped.raise()
        }
        let reading = Task {
            try await stream.collect()
        }
        for await _ in started {
            break
        }
        reading.cancel()
        await #expect(throws: AIError.cancelled) {
            try await reading.value
        }
        #expect(writerStopped.isRaised)
    }

    /// A reader whose task is cancelled after a snapshot is told so, rather than seeing the response end.
    @Test func aCancelledReaderIsToldSo() async {
        let stream = TextStream { yield in
            yield("Partial")
            await waitUntilCancelled()
        }
        let reading = Task {
            var iterator = stream.makeAsyncIterator()
            let first = try await iterator.next()
            #expect(first == "Partial")
            withUnsafeCurrentTask { $0?.cancel() }
            return try await iterator.next()
        }
        await #expect(throws: AIError.cancelled) {
            try await reading.value
        }
    }

    /// A response that stopped early never reads as complete, even to a reader that starts afterwards.
    @Test func aResponseStoppedEarlyNeverReadsAsComplete() async {
        let (started, starting) = AsyncStream<Void>.makeStream()
        let stream = TextStream { yield in
            yield("Partial")
            starting.yield()
            await waitUntilCancelled()
        }
        let reading = Task {
            try await stream.collect()
        }
        for await _ in started {
            break
        }
        reading.cancel()
        _ = await reading.result
        await #expect(throws: AIError.cancelled) {
            try await stream.collect()
        }
    }

    /// When nothing can read a stream any more, its writer stops.
    @Test func droppingAStreamStopsItsWriter() async throws {
        let (stopped, stopping) = AsyncStream<Void>.makeStream()
        try await readOneSnapshotAndLetGo(stopping)
        for await _ in stopped {
            break
        }
    }

    /// Reads the first snapshot of a stream whose writer says when it stops, then lets go of the stream.
    private func readOneSnapshotAndLetGo(_ stopping: AsyncStream<Void>.Continuation) async throws {
        let stream = TextStream { yield in
            yield("Partial")
            await waitUntilCancelled()
            stopping.yield()
        }
        var iterator = stream.makeAsyncIterator()
        #expect(try await iterator.next() == "Partial")
    }
}
