import Testing
import NamusKitCoreTesting

/// Work on the main actor that takes a number of turns, each one queued behind whatever the main actor has queued.
@MainActor
private final class Chain {
    private(set) var isDone = false

    /// Starts work that takes `turns` turns of the main actor, then says it's done.
    init(turns: Int) {
        Task { @MainActor in
            for _ in 0..<turns {
                await Task.yield()
            }
            self.isDone = true
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct SettleTests {
    /// The window outlasts what a test's work takes, even a chain of thousands of turns, so a check after it sees
    /// anything that work was going to do.
    @MainActor
    @Test func workStartedBeforeTheWindowRunsWithinIt() async {
        let chain = Chain(turns: 5_000)

        await settle()

        #expect(chain.isDone)
    }

    /// A suite's time limit cancels the test: the window then ends at once rather than running out its turns.
    @MainActor
    @Test func aCancelledWindowEndsAtOnce() async {
        let chain = Chain(turns: 5_000)
        let waiting = Task { @MainActor in await settle() }

        waiting.cancel()
        await waiting.value

        #expect(chain.isDone == false)
    }
}
