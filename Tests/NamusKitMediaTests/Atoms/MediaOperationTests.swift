import Testing
@testable import NamusKitMedia

@Suite("Media operations")
struct MediaOperationTests {
    /// Waits until the current task is cancelled: an `AsyncStream` that never yields ends when its reader is.
    static func waitForCancellation() async {
        let (never, continuation) = AsyncStream<Never>.makeStream()
        for await _ in never {}
        continuation.finish()
    }

    @Test("The output is the work's result, and the progress ends at 1")
    func deliversOutput() async throws {
        let operation = MediaOperation<Int> { reporter in
            reporter.report(0.5)
            return 42
        }
        #expect(try await operation.output == 42)
        var values: [Double] = []
        for await value in operation.progress { values.append(value) }
        #expect(values.last == 1)
    }

    @Test("Every place that awaits the output gets the same result")
    func sharesOutput() async throws {
        let operation = MediaOperation<String> { _ in "done" }
        async let first = operation.output
        async let second = operation.output
        #expect(try await [first, second] == ["done", "done"])
    }

    @Test("The work's error is the output's error")
    func deliversError() async {
        let operation = MediaOperation<Int> { _ throws(MediaError) in throw .unreadable }
        await #expect(throws: MediaError.unreadable) { try await operation.output }
    }

    @Test("Cancelling the operation stops work that waits, and the output throws cancelled")
    func cancels() async {
        let operation = MediaOperation<Int> { _ throws(MediaError) in
            await Self.waitForCancellation()
            try MediaError.checkCancellation()
            return 1
        }
        operation.cancel()
        await #expect(throws: MediaError.cancelled) { try await operation.output }
    }

    @Test("Cancelling the task that awaits the output cancels the work")
    func cancelsFromAwaitingTask() async {
        let operation = MediaOperation<Int> { _ throws(MediaError) in
            await Self.waitForCancellation()
            try MediaError.checkCancellation()
            return 1
        }
        let waiting = Task { try await operation.output }
        waiting.cancel()
        await #expect(throws: MediaError.cancelled) { try await waiting.value }
    }

    @Test("Cancelling one of two awaiting tasks cancels the shared work for both")
    func cancellingOneAwaiterCancelsAll() async {
        let operation = MediaOperation<Int> { _ throws(MediaError) in
            await Self.waitForCancellation()
            try MediaError.checkCancellation()
            return 1
        }
        let staying = Task { try await operation.output }
        let leaving = Task { try await operation.output }
        leaving.cancel()
        await #expect(throws: MediaError.cancelled) { try await leaving.value }
        await #expect(throws: MediaError.cancelled) { try await staying.value }
    }

    @Test(
        "Work cancelled on its way out that fails another way reports the cancellation",
        .timeLimit(.minutes(1))
    )
    func cancellationWinsOverOtherErrors() async {
        let operation = MediaOperation<Int> { reporter throws(MediaError) in
            reporter.report(0)
            await Self.waitForCancellation()
            // As a writer does when it's stopped partway.
            throw .encodingFailed
        }
        // The work has reported, so it's past the check the operation makes before it starts: the cancel reaches it
        // while it runs, and its own failure is what the operation has to read as the cancellation.
        var progress = operation.progress.makeAsyncIterator()
        let started = await progress.next()
        #expect(started == 0)
        operation.cancel()
        await #expect(throws: MediaError.cancelled) { try await operation.output }
    }

    @Test("A failure the work ended with before the cancel stands", .timeLimit(.minutes(1)))
    func failureBeforeCancelStands() async {
        let operation = MediaOperation<Int> { _ throws(MediaError) in throw .encodingFailed }
        // The progress ends only once the work has, so its result is settled before the cancel comes.
        for await _ in operation.progress {}
        operation.cancel()
        await #expect(throws: MediaError.encodingFailed) { try await operation.output }
    }

    @Test("Progress moves only forward, in steps of a percent or more, within 0...1")
    func filtersProgress() async throws {
        let operation = MediaOperation<Void> { reporter in
            for step in 0...1000 { reporter.report(Double(step) / 1000) }
            reporter.report(0.5)
            reporter.report(-1)
            reporter.report(.nan)
            reporter.report(7)
        }
        let collecting = Task {
            var values: [Double] = []
            for await value in operation.progress { values.append(value) }
            return values
        }
        try await operation.output
        let values = await collecting.value
        #expect(values == values.sorted())
        #expect(values.allSatisfy { (0...1).contains($0) })
        #expect(values.count <= 101)
        #expect(values.last == 1)
    }

    @Test("A reporter passes on only values that move forward by a percent, and 1 always")
    func reporterSteps() async {
        let (stream, continuation) = AsyncStream.makeStream(of: Double.self)
        let reporter = ProgressReporter(continuation)
        for value in [0, 0.005, 0.01, 0.0199, 0.025, 0.5, 0.4, 0.995, 1, 1] {
            reporter.report(value)
        }
        continuation.finish()
        var values: [Double] = []
        for await value in stream { values.append(value) }
        #expect(values == [0, 0.01, 0.025, 0.5, 0.995, 1])
    }
}
