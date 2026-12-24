import NamusKitUITesting
import SwiftUI
import Testing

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

/// The drawn tests' waits, which count turns of the main actor: no time limit, as with the kit's other drawn tests,
/// since in a full run a test on the main actor waits its turn behind every other test's drawing.
@MainActor
struct SettleTests {
    @Test("A wait for something that must happen gives it more turns than the drawn settle window holds")
    func untilDoneOutlastsTheWindow() async {
        let chain = Chain(turns: 50)

        await settle { chain.isDone }

        #expect(chain.isDone)
    }

    @Test("A drawn wait for something that must happen gives it more turns than the drawn settle window holds")
    func drawnUntilDoneOutlastsTheWindow() async {
        let drawn = DrawnAccessibility(Color.clear.frame(width: 1, height: 1))
        let chain = Chain(turns: 50)

        await settle(drawn) { chain.isDone }

        #expect(chain.isDone)
    }

    @Test("The drawn settle window runs a drawing's work, and ends after its turns whatever is still to come")
    func drawnWindow() async {
        let drawn = DrawnAccessibility(Color.clear.frame(width: 1, height: 1))
        let quick = Chain(turns: 5)
        let endless = Chain(turns: 10_000)

        await settle(drawn)

        #expect(quick.isDone)
        #expect(endless.isDone == false)
    }
}
