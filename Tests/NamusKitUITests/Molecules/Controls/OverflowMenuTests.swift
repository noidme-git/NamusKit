import SwiftUI
import Testing
@testable import NamusKitUI

/// The button of a menu of more actions: one ellipsis in a circle for every component that has one, so they look, take
/// taps and show focus alike.
@MainActor
struct OverflowMenuTests {
    @Test("It draws the ellipsis in a circle, taking taps over at least the least hit size, in every direction",
          arguments: ComponentDirection.directions)
    func button(direction: LayoutDirection) throws {
        let menu = OverflowMenu {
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
        let menu = try ComponentDirection.draw(OverflowMenu { EmptyView() }, in: .solid, direction: .leftToRight)
        let safety = try ComponentDirection.draw(
            SafetyMenu(name: "Asha", reasons: [], reportQuestion: Text(verbatim: "Why?")) { _, _ in },
            in: .solid,
            direction: .leftToRight
        )
        #expect(safety.matches(menu))
    }
}
