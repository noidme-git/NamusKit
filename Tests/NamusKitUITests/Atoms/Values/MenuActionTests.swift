import SwiftUI
import Testing
@testable import NamusKitUI

/// One of the app's own items in a component's menu: what it keeps, what choosing it does, and how a menu draws it.
@MainActor
struct MenuActionTests {
    @Test("An item keeps the app's identifier, title, symbol and role, and runs what the app gave")
    func keeps() {
        let runs = MenuRuns()
        let share = MenuAction(id: "share", String("Share"), systemImage: "square.and.arrow.up") {
            runs.names.append("share")
        }
        #expect(share.id == "share")
        #expect(share.title == Text(String("Share")))
        #expect(share.systemImage == "square.and.arrow.up")
        #expect(share.role == nil)
        share.perform()
        #expect(runs.names == ["share"])
        let remove = MenuAction(id: "remove", Text(verbatim: "Remove"), role: .destructive) {}
        #expect(remove.systemImage == nil)
        #expect(remove.role == .destructive)
    }

    @Test("A menu draws an item with its symbol beside its title where it has one, and its title alone otherwise")
    func label() throws {
        func width(_ item: MenuAction) throws -> Int {
            try #require(OffscreenDrawing.image(of: MenuActionButton(item: item) {}.theme(.solid))).width
        }
        let titled = MenuAction(id: "share", String("Share")) {}
        let symbolled = MenuAction(id: "share", String("Share"), systemImage: "square.and.arrow.up") {}
        #expect(try width(symbolled) > width(titled))
    }
}

/// What a test's menu items ran, first first.
@MainActor
final class MenuRuns {
    var names: [String] = []
}
