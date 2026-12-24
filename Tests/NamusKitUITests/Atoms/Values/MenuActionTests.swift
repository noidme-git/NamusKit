import NamusKitUITesting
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

    /// Eight components each kept a copy of this rule, and one of them, the voice search's languages, ran the item it
    /// was handed whether or not its menu still held it.
    @Test("An item run by its identifier has its place written first, then runs once; one gone runs nothing")
    func runsByIdentifier() {
        let runs = MenuRuns()
        let items = [
            MenuAction(id: "a", String("A")) { runs.names.append("a") },
            MenuAction(id: "b", String("B")) { runs.names.append("b") }
        ]
        items.run("b") { runs.names.append("chosen \($0)") }
        #expect(runs.names == ["chosen 1", "b"], "its place, then the item, and never the other")
        items.run("gone") { runs.names.append("chosen \($0)") }
        #expect(runs.names == ["chosen 1", "b"], "nothing run and nothing written for an item the menu doesn't hold")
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

    @Test("An item that can't be chosen now shows the app's reason under its title, which a menu shows as its subtitle")
    func reason() throws {
        func drawn(_ reason: Text?) throws -> Pixels {
            let chat = Text(verbatim: "Chat")
            let item = MenuActionButton(chat, systemImage: "bubble.left", role: nil, reason: reason) {}
            return try ComponentDirection.draw(VStack { item }, in: .solid, direction: .leftToRight)
        }
        let withReason = try drawn(ComponentDirection.probe(ComponentDirection.blue))
        #expect(!withReason.rows(showing: ComponentDirection.blue).isEmpty, "the reason shows")
        let without = try drawn(nil)
        #expect(without.rows(showing: ComponentDirection.blue).isEmpty)
        let item = MenuAction(id: "chat", String("Chat"), systemImage: "bubble.left") {}
        let fromItem = try ComponentDirection.draw(MenuActionButton(item: item) {}, in: .solid, direction: .leftToRight)
        #expect(fromItem.matches(without), "an app's item draws as the same title and symbol do")
    }
}

/// What a test's menu items ran, first first.
@MainActor
final class MenuRuns {
    var names: [String] = []
}
