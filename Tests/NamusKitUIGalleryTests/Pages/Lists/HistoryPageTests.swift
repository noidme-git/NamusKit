import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The products a person viewed: newest first, each once; one taken out from its card's menu; all cleared after
/// asking; history turned off, which keeps nothing new; what it writes; and its drawing in both directions.
@MainActor
struct HistoryPageTests {
    @Test("History lists the products viewed, newest first, each once: viewing one again moves it to the front")
    func newestFirst() {
        var history = BrowsingHistory(.items)
        #expect(history.productIDs == ["p13", "p01", "p07", "p19", "p24", "p10"])
        history.viewed("p07")
        #expect(history.productIDs == ["p07", "p13", "p01", "p19", "p24", "p10"])
        history.viewed("p02")
        #expect(history.productIDs.first == "p02")
        #expect(history.productIDs.count == 7)
    }

    @Test("Remove from History takes one product out, and the rest keep their order")
    func removeOne() {
        var history = BrowsingHistory(.items)
        history.remove("p01")
        #expect(history.productIDs == ["p13", "p07", "p19", "p24", "p10"])
        #expect(BrowsingHistory(.removed).productIDs == history.productIDs)
        history.remove("p99")
        #expect(history.productIDs.count == 5, "a product the history doesn't hold changes nothing")
    }

    @Test("Undo puts a product removed back in its place; one let go, or cleared with the rest, stays gone")
    func undoRemove() {
        var history = BrowsingHistory(.items)
        history.remove("p07")
        #expect(history.removal == BrowsingHistory.Removal(id: "p07", index: 2))
        history.undoRemove()
        #expect(history.productIDs == ["p13", "p01", "p07", "p19", "p24", "p10"], "back in its place")
        #expect(history.removal == nil)
        #expect(BrowsingHistory(.removed).removal?.id == "p01", "the removed state offers to put it back")
        history.remove("p13")
        history.keepRemoved()
        history.undoRemove()
        #expect(!history.productIDs.contains("p13"))
        history.remove("p10")
        history.clear()
        history.undoRemove()
        #expect(history.productIDs.isEmpty, "Clear All lets a removal go with the rest")
    }

    @Test("A product viewed again before Undo is put back once, in its old place")
    func undoAfterViewingAgain() {
        var history = BrowsingHistory(.items)
        history.remove("p19")
        history.viewed("p19")
        history.undoRemove()
        #expect(history.productIDs == ["p13", "p01", "p07", "p19", "p24", "p10"])
    }

    @Test("A card's Remove from History takes its product out of the page's history, offering to put it back")
    func removalAction() {
        let history = HeldValue(BrowsingHistory(.items))
        let action = HistoryPage.removal(of: "p01", from: history.binding)
        #expect(action.id == "removeFromHistory")
        action.perform()
        #expect(history.value.productIDs == ["p13", "p07", "p19", "p24", "p10"])
        #expect(history.value.removal?.id == "p01")
    }

    @Test("Clear All, once confirmed, writes how many it cleared, never which, and leaves the page empty")
    func clearAll() {
        let log = ComponentLog()
        var history = BrowsingHistory(.items)
        HistoryPage.clear(&history, events: PageEvents(log: log.log))
        #expect(history.productIDs.isEmpty)
        #expect(history.phase == .empty)
        #expect(log.written == [Written(.info, "historyCleared count=6")])
        #expect(log.sink.entries.allSatisfy { $0.category == PageEvents.category })
    }

    @Test("Turned off, a product viewed isn't kept, and what was kept stays until it's removed or cleared")
    func turnedOff() {
        var history = BrowsingHistory(.turnedOff)
        #expect(!history.isOn)
        let kept = history.productIDs
        #expect(!kept.isEmpty)
        history.viewed("p02")
        #expect(history.productIDs == kept, "nothing new is kept while it's off")
        history.isOn = true
        history.viewed("p02")
        #expect(history.productIDs.first == "p02")
        #expect(BrowsingHistory(.items).isOn, "history is on until a person turns it off")
    }

    @Test("Turning history off or on writes it at notice, and setting it to what it is writes nothing")
    func toggleWritten() {
        let log = ComponentLog()
        var history = BrowsingHistory(.items)
        HistoryPage.turn(&history, on: false, events: PageEvents(log: log.log))
        HistoryPage.turn(&history, on: false, events: PageEvents(log: log.log))
        HistoryPage.turn(&history, on: true, events: PageEvents(log: log.log))
        #expect(log.written == [
            Written(.notice, "historyToggled on=false"),
            Written(.notice, "historyToggled on=true")
        ])
        #expect(history.isOn)
    }

    @Test("Each state shows its products, or the empty page: one that says history is off where it is")
    func phases() {
        #expect(BrowsingHistory(.items).phase == .loaded)
        #expect(BrowsingHistory(.removed).phase == .loaded)
        #expect(BrowsingHistory(.turnedOff).phase == .loaded)
        #expect(BrowsingHistory(.empty).phase == .empty)
        #expect(BrowsingHistory(.empty).isOn)
        var off = BrowsingHistory(.turnedOff)
        off.clear()
        #expect(off.phase == .empty)
        #expect(!off.isOn, "clearing leaves history off")
    }

    @Test("A card's Remove from History is its own menu item, which the card writes by its place")
    func removeFromCard() throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            HistoryPage(state: .items).frame(width: PhoneScreen.width, height: PhoneScreen.height).log(log.log)
        )
        try drawn.performAction(named: "Remove from History")
        let own = log.sink.entries.filter { $0.category == ProductCardEvents.category && $0.level == .info }
        #expect(own.map(Written.init) == [Written(.info, "menuItemChosen index=0")])
    }

    @Test(
        "Each state is drawn in the grid template, and nothing written carries the shop's words",
        arguments: HistoryState.allCases
    )
    func states(state: HistoryState) {
        let entries = PageChecks.entries(of: NavigationStack { HistoryPage(state: state) })
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        let phase = state == .empty ? "empty" : "loaded"
        #expect(written.first == Written(.notice, "appeared phase=\(phase)"))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords)
        let applied = AppliedAccessibilityReading.values(
            in: HistoryPage(state: state).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: HistoryState.allCases)
    func draws(state: HistoryState) throws {
        try PhoneScreen.expectDraws(HistoryPage(state: state))
    }
}
