import Synchronization
import Testing
import NamusKitCoreTesting

/// A count of checks that work elsewhere could make, read under a lock.
private final class Checks: Sendable {
    let count = Mutex(0)

    /// Counts a check, and says whether there have been more than `limit`.
    func next(beyond limit: Int) -> Bool {
        count.withLock { count in
            count += 1
            return count > limit
        }
    }
}

@MainActor
private final class Screen {
    var isReady = false
}

@Suite(.timeLimit(.minutes(1))) struct EventuallyTests {
    @Test func aConditionThatHoldsAlreadyEndsTheWaitAtOnce() async {
        #expect(await eventually { true })
    }

    /// No count of turns bounds the wait, so a machine slow enough to need many turns still sees the condition hold.
    @Test func theWaitLastsAsManyTurnsAsTheConditionTakes() async {
        let checks = Checks()

        #expect(await eventually { checks.next(beyond: 50_000) })
        #expect(checks.count.withLock { $0 } == 50_001)
    }

    @Test func theWaitEndsWhenWorkElsewhereMakesTheConditionHold() async {
        let flag = Mutex(false)
        Task.detached { flag.withLock { $0 = true } }

        #expect(await eventually { flag.withLock { $0 } })
    }

    /// A suite's time limit cancels the test: the wait then ends with the condition as it is, and the test's
    /// expectation fails instead of the run hanging.
    @Test func aCancelledWaitEndsWithTheConditionAsItIs() async {
        let waiting = Task { await eventually { false } }

        waiting.cancel()

        #expect(await waiting.value == false)
    }

    @MainActor
    @Test func theConditionReadsTheCallersStateWhereItIs() async {
        let screen = Screen()
        Task { @MainActor in screen.isReady = true }

        #expect(await eventually { screen.isReady })
    }

    @Test func theConditionMayWaitOnOtherWork() async {
        let checks = Checks()

        #expect(await eventually { await Task.detached { checks.next(beyond: 3) }.value })
    }
}
