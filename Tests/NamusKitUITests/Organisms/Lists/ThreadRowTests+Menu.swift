import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A conversation's row with the app's own menu items after its actions: what VoiceOver offers, what each item runs
/// and what it writes.
extension ThreadRowTests {
    /// The app's two items, each writing its name to `runs` when chosen.
    static func menuItems(_ runs: MenuRuns) -> [MenuAction] {
        [
            MenuAction(id: "report", String("Report"), systemImage: "flag") { runs.names.append("report") },
            MenuAction(id: "block", String("Block"), systemImage: "hand.raised", role: .destructive) {
                runs.names.append("block")
            }
        ]
    }

    /// A row's menu and VoiceOver's actions held only the row's own, so an app's "Report" had no place on it.
    @Test("VoiceOver offers the app's items after the row's own actions and Try Again, each under its title")
    func menuItemActions() {
        let items = Self.menuItems(MenuRuns())
        let failed = ThreadRowLook.accessibility(
            title: "Asha Rao",
            actions: [.markRead],
            photo: LoadedImageReading(.failed, of: Self.bike, hasLoader: true),
            menuItems: items
        )
        #expect(AccessibilityWords(failed).actionNames == ["Mark as Read", "Try Again", "Report", "Block"])
        #expect(failed.actions.last?.action == ViewAccessibility.ActionValue(ThreadRowLook.Choice.menuItem("block")))
        let plain = ThreadRowLook.accessibility(title: "Asha Rao", actions: [], menuItems: items)
        #expect(AccessibilityWords(plain).actionNames == ["Report", "Block"], "items alone, with no action of its own")
    }

    @Test("Choosing an item runs it and writes its place in the menu, never its words or the conversation")
    func choosingMenuItem() throws {
        let runs = MenuRuns()
        let log = ComponentLog()
        let row = ThreadRow(Self.unread, actions: [.markRead], menuItems: Self.menuItems(runs)) {} perform: { _ in }
        let drawn = DrawnAccessibility(row.frame(width: 360).log(log.log))
        try drawn.performAction(named: "Block")
        try drawn.performAction(named: "Report")
        #expect(runs.names == ["block", "report"])
        let own = log.sink.entries.filter { $0.category == ThreadRowEvents.category }
        #expect(own.map(Written.init) == [
            Written(.info, "menuItemChosen index=1"),
            Written(.info, "menuItemChosen index=0")
        ])
        for words in ["Report", "report", "Block", "block", "Asha", "t1"] {
            #expect(log.sink.entries.allSatisfy { !$0.message.contains(words) }, "\(words)")
        }
    }

    @Test("An item the menu no longer holds runs nothing and writes nothing")
    func staleMenuItem() {
        let runs = MenuRuns()
        let log = ComponentLog()
        ThreadRowLook.run(menuItem: "gone", in: Self.menuItems(runs), events: ThreadRowEvents(log: log.log))
        #expect(runs.names.isEmpty)
        #expect(log.sink.entries.isEmpty)
    }
}
