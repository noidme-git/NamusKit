import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// A time limit ends with the first of the work, the limit on the injected clock, and the caller's cancellation, and
/// never waits for work that ignores being cancelled.
@Suite(.timeLimit(.minutes(1)))
struct TimeLimitTests {
    let clock = ManualClock()

    var limit: TimeLimit {
        TimeLimit(stopwatch: Stopwatch(clock))
    }

    @Test("Work that ends in time finishes, and its timer stops")
    func finishes() async {
        let outcome = await limit.run(within: .seconds(5)) {}
        guard case .finished = outcome else {
            Issue.record("\(outcome)")
            return
        }
        #expect(clock.sleeperCount == 0)
    }

    @Test("Work that throws in time hands its error back")
    func throwsError() async {
        let outcome = await limit.run(within: .seconds(5)) { throw TestFailure.refused }
        guard case .threw(let error) = outcome else {
            Issue.record("\(outcome)")
            return
        }
        #expect(error is TestFailure)
    }

    @Test("Work still running at the limit times out and is cancelled")
    func timesOut() async throws {
        let gate = Gate()
        let noticed = Gate()
        let run = Task { [limit] in
            await limit.run(within: .seconds(5)) {
                do {
                    try await gate.wait()
                } catch {
                    noticed.open()
                    throw error
                }
            }
        }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        #expect(clock.sleeperCount == 1, "not yet")
        clock.advance(by: .seconds(1))
        guard case .timedOut = await run.value else {
            Issue.record("didn't time out")
            return
        }
        // The cancelled work notices in its own time; the caller didn't wait for it.
        try await noticed.wait()
    }

    @Test("Work that ignores cancellation doesn't hold up the caller")
    func ignoresCancellation() async {
        let gate = Gate()
        let run = Task { [limit] in
            await limit.run(within: .seconds(1)) { await gate.waitIgnoringCancellation() }
        }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        guard case .timedOut = await run.value else {
            Issue.record("didn't time out")
            return
        }
        gate.open()
    }

    @Test("A cancelled caller ends at once, whatever the work does")
    func cancelled() async {
        let gate = Gate()
        let run = Task { [limit] in
            await limit.run(within: .seconds(60)) { await gate.waitIgnoringCancellation() }
        }
        await clock.waitForSleepers(count: 1)
        run.cancel()
        guard case .cancelled = await run.value else {
            Issue.record("wasn't cancelled")
            return
        }
        gate.open()
    }

    @Test("A caller cancelled before it begins ends at once")
    func cancelledBeforeItBegins() async {
        let run = Task { [limit] in
            withUnsafeCurrentTask { $0?.cancel() }
            return await limit.run(within: .seconds(60)) {}
        }
        let outcome = await run.value
        switch outcome {
        case .cancelled, .finished:
            break
        default:
            Issue.record("\(outcome)")
        }
    }

    @Test("A limit already passed times out work that hasn't ended")
    func zeroLimit() async {
        let gate = Gate()
        let outcome = await limit.run(within: .zero) { try await gate.wait() }
        guard case .timedOut = outcome else {
            Issue.record("\(outcome)")
            return
        }
    }
}
