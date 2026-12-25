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

    /// Its loop filtered its turns by the check rather than ending at it, so it asked all 200 times, and a drawn check
    /// drew 200 times in one turn of the run loop: on iOS, under the release gate's layout loop debugging, a "layout
    /// feedback loop" that ended the test process (the shop banner's art).
    @Test("A wait stops asking once what it waits for holds, drawn or not")
    func stopsOnceDone() async {
        var asked = 0
        await settle {
            asked += 1
            return asked >= 3
        }
        #expect(asked == 3)
        let drawn = DrawnAccessibility(Color.clear.frame(width: 1, height: 1))
        var drawnAsked = 0
        await settle(drawn) {
            drawnAsked += 1
            return true
        }
        #expect(drawnAsked == 1)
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

    /// The drawn tests waited with loops of their own that drew a fixed number of times, which work handed off the
    /// main actor, such as an image's load, can outlast: the drawn wait draws each view until what it waits for holds.
    @Test("A drawn wait over several views draws each after every turn until its fact holds, past the settle window")
    func drawnUntilDoneDrawsEach() async {
        let told = [HeldValue(false), HeldValue(false)]
        let drawn = told.map { Stage(TakesTurns(turns: 50, told: $0)) }

        await settle(drawn) { told.allSatisfy(\.value) }

        #expect(told.map(\.value) == [true, true], "each view drew the change its work made")
    }
}

/// A view whose own work takes a number of turns of the main actor, then changes its state, which it tells only as it
/// draws the change, as a screen's next update would.
private struct TakesTurns: View {
    let turns: Int
    let told: HeldValue<Bool>
    @State private var isDone = false

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .task {
                for _ in 0..<turns {
                    await Task.yield()
                }
                isDone = true
            }
            .onChange(of: isDone) { _, isDone in
                told.value = isDone
            }
    }
}
