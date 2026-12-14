import NamusKitCore
import Synchronization
import Testing

/// Work that ignores cancellation: it ends only when the test releases it, as the test says.
private final class HeldWork: Sendable {
    typealias WorkError = DeadlineTests.WorkError

    private struct State {
        var release: CheckedContinuation<Result<Int, WorkError>, Never>?
        var wasCancelled = false
    }

    private let state = Mutex(State())
    private let (startedStream, started) = AsyncStream<Void>.makeStream()

    /// Runs until released, and ends as the release says.
    func run() async throws(WorkError) -> Int {
        let result = await withCheckedContinuation { continuation in
            state.withLock { $0.release = continuation }
            started.yield()
        }
        state.withLock { $0.wasCancelled = Task.isCancelled }
        return try result.get()
    }

    /// Returns once the work has started.
    func waitUntilStarted() async {
        var iterator = startedStream.makeAsyncIterator()
        _ = await iterator.next()
    }

    /// Lets the work end with `result`.
    func release(with result: Result<Int, WorkError>) {
        let release = state.withLock { state in
            defer { state.release = nil }
            return state.release
        }
        release?.resume(returning: result)
    }

    /// Whether the work saw its task cancelled when it ended.
    var wasCancelled: Bool { state.withLock { $0.wasCancelled } }
}

/// Work held to a time limit on an injected clock: the caller gets the result in time, the error it asked for at the
/// limit, and the one it asked for at once when it's cancelled, so a timeout and a cancellation are told apart. Work
/// that outlives the wait hands how it ended to the late-end hook, exactly once, with why the wait stopped. With no
/// limit, only the work's end or a cancellation ends the wait.
@Suite(.timeLimit(.minutes(1)))
struct DeadlineTests {
    /// What the tests' work throws, and what their callers throw when they stop waiting.
    enum WorkError: Error, Equatable {
        case failed
        case timedOut
        case cancelled

        init(_ ending: Deadline.Ending) {
            self = switch ending {
            case .timedOut: .timedOut
            case .cancelled: .cancelled
            }
        }
    }

    /// A late end and why the wait stopped, as the hook hands them over.
    struct LateEnd: Equatable {
        let result: Result<Int, WorkError>
        let ending: Deadline.Ending
    }

    /// The work ends only once the timer is asleep, so the timer gone after can only be the call's doing.
    @Test func workThatEndsInTimeGivesItsResultLeavesNoTimerAndNoLateEnd() async throws {
        let clock = ManualClock()
        let lateEnds = Mutex(0)
        let value = try await Deadline.run(
            within: .seconds(10),
            on: Stopwatch(clock),
            orThrow: WorkError.init,
            onLateEnd: { _, _ in lateEnds.withLock { $0 += 1 } },
            { () async throws(WorkError) -> Int in
                var sleeps = clock.sleeps.makeAsyncIterator()
                _ = await sleeps.next()
                return 7
            }
        )
        #expect(value == 7)
        #expect(clock.waitingSleepCount == 0)
        #expect(lateEnds.withLock { $0 } == 0)
    }

    @Test func theWorksOwnFailureIsThrownAsItIs() async {
        let clock = ManualClock()
        await #expect(throws: WorkError.failed) {
            try await Deadline.run(within: .seconds(10), on: Stopwatch(clock), orThrow: WorkError.init) {
                () async throws(WorkError) -> Int in throw .failed
            }
        }
    }

    /// The caller doesn't wait for work that ignores its cancellation: it stops at the limit, and however the work
    /// ends later goes to the hook.
    @Test(arguments: [Result<Int, WorkError>.success(7), .failure(.failed)])
    func atTheLimitTheCallerStopsWaitingAndTheLateEndGoesToTheHookAsTimedOut(
        lateResult: Result<Int, WorkError>
    ) async throws {
        let clock = ManualClock()
        var sleeps = clock.sleeps.makeAsyncIterator()
        let work = HeldWork()
        let (lateEnds, lateEnd) = AsyncStream<LateEnd>.makeStream()
        let caller = Task {
            try await Deadline.run(
                within: .seconds(10),
                on: Stopwatch(clock),
                orThrow: WorkError.init,
                onLateEnd: { lateEnd.yield(LateEnd(result: $0, ending: $1)) },
                { () async throws(WorkError) in try await work.run() }
            )
        }
        await work.waitUntilStarted()
        #expect(await sleeps.next()?.offset == .seconds(10))
        clock.advance(by: .seconds(9))
        #expect(clock.waitingSleepCount == 1)
        clock.advance(by: .seconds(1))
        await #expect(throws: WorkError.timedOut) { try await caller.value }

        work.release(with: lateResult)
        var ends = lateEnds.makeAsyncIterator()
        #expect(await ends.next() == LateEnd(result: lateResult, ending: .timedOut))
        #expect(work.wasCancelled)
    }

    /// With a limit or with none, the same way. With a limit, the caller is cancelled only once the timer is asleep, so
    /// the timer gone after can only be the call's doing.
    @Test(arguments: [Duration.seconds(10), nil])
    func cancellingTheCallerStopsTheWaitAtOnceCancelsTheWorkAndHandsOverItsLateEndAsCancelled(
        within limit: Duration?
    ) async throws {
        let clock = ManualClock()
        var sleeps = clock.sleeps.makeAsyncIterator()
        let work = HeldWork()
        let (lateEnds, lateEnd) = AsyncStream<LateEnd>.makeStream()
        let caller = Task {
            try await Deadline.run(
                within: limit,
                on: Stopwatch(clock),
                orThrow: WorkError.init,
                onLateEnd: { lateEnd.yield(LateEnd(result: $0, ending: $1)) },
                { () async throws(WorkError) in try await work.run() }
            )
        }
        await work.waitUntilStarted()
        if let limit { #expect(await sleeps.next()?.offset == limit) }
        caller.cancel()
        await #expect(throws: WorkError.cancelled) { try await caller.value }
        #expect(clock.waitingSleepCount == 0)

        work.release(with: .success(7))
        var ends = lateEnds.makeAsyncIterator()
        #expect(await ends.next() == LateEnd(result: .success(7), ending: .cancelled))
        #expect(work.wasCancelled)
    }

    /// With no limit no timer is set, so however far the clock moves the caller waits for the work's own end.
    @Test func withNoLimitTheCallerWaitsForTheWorkHoweverLongItTakes() async throws {
        let clock = ManualClock()
        let work = HeldWork()
        let caller = Task {
            try await Deadline.run(within: nil, on: Stopwatch(clock), orThrow: WorkError.init) {
                () async throws(WorkError) in try await work.run()
            }
        }
        await work.waitUntilStarted()
        #expect(clock.waitingSleepCount == 0)
        clock.advance(by: .seconds(365 * 24 * 60 * 60))
        work.release(with: .success(7))
        #expect(try await caller.value == 7)
        #expect(!work.wasCancelled)
    }

    /// A limit of no time, or less, has passed already: the caller stops waiting without the clock moving.
    @Test(arguments: [Duration.zero, .seconds(-1)])
    func aLimitThatHasAlreadyPassedStopsTheWaitAtOnce(limit: Duration) async throws {
        let clock = ManualClock()
        let work = HeldWork()
        let caller = Task {
            try await Deadline.run(within: limit, on: Stopwatch(clock), orThrow: WorkError.init) {
                () async throws(WorkError) in try await work.run()
            }
        }
        await #expect(throws: WorkError.timedOut) { try await caller.value }
        await work.waitUntilStarted()
        work.release(with: .success(7))
    }
}
