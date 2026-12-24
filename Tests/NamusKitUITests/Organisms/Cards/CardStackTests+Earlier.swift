import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A deck opened partway through, with the swipes made before it.
extension CardStackTests {
    @Test("A deck opened with earlier swipes keeps their cards off, and undo brings back the latest, as far as allowed")
    func openedWithEarlierSwipes() {
        let earlier = [
            CardSwipe(id: "a", direction: .left, kind: .pass),
            CardSwipe(id: "b", direction: .right, kind: .like)
        ]
        let log = ComponentLog()
        let told = Told()
        let state = CardStackState(swipes: earlier)
        #expect(state.canUndo)
        let stage = Stage(Self.stack(state: state, told: told, log: log.log))
        state.swipe(.up)
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.swiped == [CardSwipe(id: "c", direction: .up, kind: .highlight)], "the first card left on top")
        state.undo()
        state.undo()
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.undone.map(\.id) == ["c"], "one step, by default")

        let twoSteps = CardStackState(swipes: earlier, undoLimit: 2)
        let undone = Told()
        let again = Stage(Self.stack(state: twoSteps, told: undone, log: log.log))
        twoSteps.undo()
        twoSteps.undo()
        twoSteps.undo()
        again.show(Self.stack(state: twoSteps, told: undone, log: log.log))
        #expect(undone.undone == Array(earlier.reversed()), "the latest first, as many as the limit")
        #expect(!CardStackState<String>(swipes: []).canUndo)
    }
}
