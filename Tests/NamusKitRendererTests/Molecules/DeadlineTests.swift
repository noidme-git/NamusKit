import Foundation
import NamusKitCore
import NamusKitTesting
import Synchronization
import Testing
@testable import NamusKitRenderer

/// Work that ignores cancellation: it ends only when the test releases it.
private final class HeldWork: Sendable {
    private struct State {
        var release: CheckedContinuation<Void, Never>?
        var wasCancelled = false
    }

    private let state = Mutex(State())
    private let (startedStream, started) = AsyncStream<Void>.makeStream()

    /// Runs until released, and returns `value`.
    func run(returning value: Int) async -> Int {
        await withCheckedContinuation { continuation in
            state.withLock { $0.release = continuation }
            started.yield()
        }
        state.withLock { $0.wasCancelled = Task.isCancelled }
        return value
    }

    /// Returns once the work has started.
    func waitUntilStarted() async {
        var iterator = startedStream.makeAsyncIterator()
        _ = await iterator.next()
    }

    /// Lets the work end.
    func release() {
        let release = state.withLock { state in
            defer { state.release = nil }
            return state.release
        }
        release?.resume()
    }

    /// Whether the work saw its task cancelled when it ended.
    var wasCancelled: Bool { state.withLock { $0.wasCancelled } }
}

/// Work held to a time limit: the caller gets the result in time, `Passed` at the limit, and `CancellationError` at
/// once when it's cancelled; work that outlives the wait hands how it ended to the late-end hook, exactly once, with
/// why the wait stopped, so a caller can tell a timeout from a cancellation.
@Suite(.timeLimit(.minutes(1)))
struct DeadlineTests {
    /// A late end and why the wait stopped, as the hook hands them over.
    struct LateEnd: Equatable {
        let value: Int?
        let ending: Deadline.Ending
    }

    @Test func cancellingTheCallerEndsTheWaitAtOnceCancelsTheWorkAndHandsOverItsLateEndAsCancelled() async throws {
        let clock = ManualClock()
        let work = HeldWork()
        let (lateEnds, lateEnd) = AsyncStream<LateEnd>.makeStream()
        let caller = Task {
            try await Deadline.run(
                within: .seconds(10),
                on: Stopwatch(clock),
                onLateEnd: { lateEnd.yield(LateEnd(value: try? $0.get(), ending: $1)) },
                { await work.run(returning: 7) }
            )
        }
        await work.waitUntilStarted()
        caller.cancel()
        await #expect(throws: CancellationError.self) { try await caller.value }
        work.release()
        var ends = lateEnds.makeAsyncIterator()
        #expect(await ends.next() == LateEnd(value: 7, ending: .cancelled))
        #expect(work.wasCancelled)
    }

    @Test func atTheLimitTheCallerGetsPassedAndTheLateResultGoesToTheHookAsTimedOut() async throws {
        let clock = ManualClock()
        let work = HeldWork()
        let (lateEnds, lateEnd) = AsyncStream<LateEnd>.makeStream()
        let caller = Task {
            try await Deadline.run(
                within: .seconds(10),
                on: Stopwatch(clock),
                onLateEnd: { lateEnd.yield(LateEnd(value: try? $0.get(), ending: $1)) },
                { await work.run(returning: 7) }
            )
        }
        await work.waitUntilStarted()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))
        await #expect(throws: Deadline.Passed.self) { try await caller.value }
        work.release()
        var ends = lateEnds.makeAsyncIterator()
        #expect(await ends.next() == LateEnd(value: 7, ending: .timedOut))
    }

    @Test func workThatEndsInTimeGivesItsResultAndNoLateEnd() async throws {
        let clock = ManualClock()
        let lateEnds = Mutex(0)
        let result = try await Deadline.run(
            within: .seconds(10),
            on: Stopwatch(clock),
            onLateEnd: { _, _ in lateEnds.withLock { $0 += 1 } },
            { 7 }
        )
        #expect(result == 7)
        #expect(lateEnds.withLock { $0 } == 0)
    }
}
