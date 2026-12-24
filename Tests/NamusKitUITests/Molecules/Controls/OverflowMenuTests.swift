import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The kit's menu of more actions, and the button every component's menu of more actions opens from: one ellipsis in a
/// circle, so they look, take taps and show focus alike.
@MainActor
struct OverflowMenuTests {
    typealias Written = LogCoverageTests.Written

    static func items(_ chosen: HeldValue<[String]>? = nil) -> [MenuAction] {
        [
            MenuAction(id: "edit", String("Edit"), systemImage: "pencil") { chosen?.value.append("edit") },
            MenuAction(id: "delete", String("Delete"), systemImage: "trash", role: .destructive) {
                chosen?.value.append("delete")
            }
        ]
    }

    @Test("It draws the ellipsis in a circle, taking taps over at least the least hit size, in every direction",
          arguments: ComponentDirection.directions)
    func button(direction: LayoutDirection) throws {
        let menu = OverflowMenuButton {
            Button(String("Share")) {}
        }
        let pixels = try ComponentDirection.draw(menu, in: .solid, direction: direction)
        // Eight points of room around it, two pixels a point.
        let side = Int(HitArea.minimumSize + 16) * 2
        #expect(pixels.width >= side && pixels.height >= side)
        #expect(pixels.hasVisiblePixels)
        #expect(OverflowMenuLook.symbol == "ellipsis.circle")
    }

    @Test("A person's safety menu opens from the same button as every other menu of more actions")
    func shared() throws {
        let menu = try ComponentDirection.draw(OverflowMenuButton { EmptyView() }, in: .solid, direction: .leftToRight)
        let safety = try ComponentDirection.draw(
            SafetyMenu(name: "Asha", reasons: [], reportQuestion: Text(verbatim: "Why?")) { _, _ in },
            in: .solid,
            direction: .leftToRight
        )
        #expect(safety.matches(menu))
    }

    /// The kit's ellipsis button was internal, so an app with a menu of its own drew its own button, named its own way.
    @Test("The kit's menu of more actions is named More actions, unless the app names it")
    func name() {
        #expect(AccessibilityWords(OverflowMenuLook.accessibility()).label == "More actions")
        let named = OverflowMenuLook.accessibility(name: .given(Text(verbatim: "Photo actions")))
        #expect(AccessibilityWords(named).label == "Photo actions")
        #expect(AppliedAccessibilityReading.values(in: OverflowMenu(items: Self.items()))
            .contains(OverflowMenuLook.accessibility()))
        #expect(AppliedAccessibilityReading.values(in: OverflowMenu(String("Photo actions"), items: Self.items()))
            .contains(named))
    }

    @Test("With no items it draws nothing")
    func empty() throws {
        let pixels = try ComponentDirection.draw(OverflowMenu(items: []), in: .solid, direction: .leftToRight)
        #expect(!pixels.hasVisiblePixels)
        #expect(!AppliedAccessibilityReading.values(in: OverflowMenu(items: []))
            .contains(OverflowMenuLook.accessibility()))
    }

    @Test("Choosing an item writes its place, never its words or identifier, then runs it")
    func choosing() {
        let log = ComponentLog()
        let chosen = HeldValue<[String]>([])
        let items = Self.items(chosen)
        let events = OverflowMenuEvents(log: log.log)
        OverflowMenuLook.choose("delete", in: items, events: events)
        OverflowMenuLook.choose("gone", in: items, events: events)
        #expect(chosen.value == ["delete"], "an item no longer offered runs nothing")
        #expect(log.written == [Written(.info, "menuItemChosen index=1")])
        #expect(log.sink.entries.allSatisfy { $0.category == OverflowMenuEvents.category })
        #expect(!log.written.contains { $0.message.contains("delete") || $0.message.contains("Delete") })
    }

    @Test("It draws the same button as every other menu of more actions")
    func sameButton() throws {
        let kit = try ComponentDirection.draw(OverflowMenuButton { EmptyView() }, in: .solid, direction: .leftToRight)
        let menu = try ComponentDirection.draw(OverflowMenu(items: Self.items()), in: .solid, direction: .leftToRight)
        #expect(menu.matches(kit))
    }
}
