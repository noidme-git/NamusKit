import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// An icon button with a count on it, such as a cart's: one control, read by its name then its count, whose badge sits
/// over the symbol's top trailing corner and passes every tap to the button.
@MainActor
struct IconButtonBadgeTests {
    /// A cart button, as an app draws one.
    static func cart(_ count: Int, style: IconButton.Style = .borderless) -> IconButton {
        IconButton(String("Cart"), systemImage: "cart", style: style, badge: count) {}
    }

    @Test("A badged button is one element: VoiceOver reads its name, then its count")
    func readsNameThenCount() {
        let accessibility = Self.cart(3).accessibility
        #expect(accessibility.label == .words(.given(Text(String("Cart")))))
        #expect(accessibility.englishValue == "3")
        #expect(accessibility.activation != nil, "activating it is the button's tap")
    }

    @Test("A count above the badge's maximum reads as more than the maximum, as the badge shows it")
    func readsOverflow() {
        #expect(Self.cart(250).accessibility.englishValue == "More than 99")
        #expect(Self.cart(99).accessibility.englishValue == "99")
    }

    @Test("Without a count the button reads as an unbadged one does", arguments: [0, -2])
    func noCount(count: Int) {
        let plain = IconButton(String("Cart"), systemImage: "cart") {}
        #expect(Self.cart(count).accessibility == plain.accessibility)
        #expect(Self.cart(count).accessibility.value == nil)
    }

    @Test("Drawn, the badge is skipped by VoiceOver and the button reads the count; with none, no badge is drawn")
    func drawn() {
        let applied = AppliedAccessibilityReading.values(in: Self.cart(3))
        let plain = AppliedAccessibilityReading.values(in: Self.cart(0))
        // The symbol is hidden in both, as an icon button's always is: the badge adds one hidden part more.
        let hidden = { (values: [ViewAccessibility]) in values.count { $0 == .hidden } }
        #expect(hidden(applied) == hidden(plain) + 1, "the badge is a mark on the button, never an element of its own")
        #expect(applied.contains(Self.cart(3).accessibility))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility), "taps over the minimum area")
        #expect(plain.contains(Self.cart(0).accessibility), "no count, no badge, and the button reads as a plain one")
    }

    @Test("Activating a badged button runs its tap, written as any icon button's, never its count")
    func activation() throws {
        let log = ComponentLog()
        var taps = 0
        let button = IconButton(String("Cart"), systemImage: "cart", style: .floating, badge: 3) { taps += 1 }
        try DrawnAccessibility(button.log(log.log)).activate(named: "Cart")
        #expect(taps == 1)
        #expect(log.written == [Written(.info, "tapped style=floating role=none")])
    }

    @Test(
        "The badge sits at the button's trailing side: the right left to right, the left right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func trailingCorner(family: Theme.Family, direction: LayoutDirection) throws {
        let fill = family.theme.palette(for: .light).accent.fill
        // The symbol in another tone, so only the badge draws the accent's fill.
        let button = Self.cart(3, style: .borderless(.success))
        try ComponentDirection.expect(fill, isLeading: false, in: button, family: family, direction: direction)
    }

    @Test("A badge in the middle of the top edge, as the jump button's count, sits over the button's middle both ways",
          arguments: ComponentDirection.directions)
    func topCentre(direction: LayoutDirection) throws {
        let badge = IconButtonBadge(count: 3, tone: .danger, placement: .topCentre)
        let button = IconButton(
            title: Text(verbatim: "Down"),
            systemImage: "chevron.down",
            style: .borderless(.success),
            role: nil,
            badge: badge
        ) {}
        let family = Theme.Family.solid
        let fill = family.theme.palette(for: .light).danger.fill
        let pixels = try ComponentDirection.draw(button, in: family, direction: direction)
        let badgeMiddle = try #require(pixels.centreColumn(of: fill))
        let middle = try ComponentDirection.inkCentre(of: pixels)
        #expect(abs(badgeMiddle - middle) <= 2, "\(direction): the badge at \(badgeMiddle), the button at \(middle)")
    }
}
