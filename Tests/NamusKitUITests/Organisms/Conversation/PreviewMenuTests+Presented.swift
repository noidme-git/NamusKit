import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The public modifier, drawn: the app sets `isPresented`, the menu comes up over the held view, and an action chosen
/// closes it, sets `isPresented` back to false, and runs once the menu has gone.
extension PreviewMenuTests {
    /// Whether the menu shows, as an app's state holds it.
    @MainActor
    @Observable
    final class Holding {
        var isPresented = false
    }

    /// A note with its menu, laid in place: the Mac presents nothing off screen, and the views a presentation shows
    /// tell the view under them nothing, so a drawing reads the menu only where it's laid in place.
    static func heldNote(_ holding: Holding, runs: HeldValue<[String]>, log: Log) -> some View {
        Text(verbatim: "See you at 5")
            .padding()
            .previewMenu(
                isPresented: Binding { holding.isPresented } set: { holding.isPresented = $0 },
                actions: actions(runs: runs)
            )
            .environment(\.overScreenPlacement, .inPlace)
            .environment(\.forcedAccessibility, .reducesMotion)
            .frame(width: 390, height: 844)
            .log(log)
    }

    /// Lets what the drawing queued run, and draws it again, as a screen's next updates do: the menu takes a few to
    /// come up and go, each step's state drawn by the next.
    static func settleDrawing(_ drawn: DrawnAccessibility) async {
        for _ in 0..<4 {
            await settle()
            drawn.draw()
        }
    }

    /// Nothing drew the public modifier, so a change that dropped running the chosen action once the menu went, or
    /// that never set `isPresented` back to false, passed every test, and no chosen action would ever run.
    @Test("Held, the menu comes up; an action chosen closes it, sets isPresented to false, and runs once it's gone")
    func presented() async throws {
        let log = ComponentLog()
        let holding = Holding()
        let runs = HeldValue<[String]>([])
        let drawn = DrawnAccessibility(Self.heldNote(holding, runs: runs, log: log.log))
        #expect(!drawn.applied.contains(PreviewMenuLook.accessibility), "nothing over the screen yet")
        holding.isPresented = true
        await Self.settleDrawing(drawn)
        try #require(drawn.applied.contains(PreviewMenuLook.accessibility), "the menu over the screen")
        let delete = MenuActionButton.accessibility(Self.actions(runs: HeldValue([]))[1])
        try drawn.activate { $0 == delete }
        #expect(runs.value.isEmpty, "not while the menu shows")
        await Self.settleDrawing(drawn)
        #expect(!holding.isPresented, "the menu set it back to false")
        #expect(!drawn.applied.contains(PreviewMenuLook.accessibility), "the menu has gone")
        #expect(runs.value == ["delete"], "the action ran once the menu had gone")
        await Self.settleDrawing(drawn)
        #expect(runs.value == ["delete"], "once")
        #expect(log.written == [
            Written(.notice, "shown"),
            Written(.notice, "dismissed reason=action"),
            Written(.info, "actionChosen index=1")
        ], "its place written as it runs, once the menu has gone")
    }
}
