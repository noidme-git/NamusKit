import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Choosing a line in the cart, such as to buy some of the lines now, with a mark at the row's leading edge, while its
/// stepper and its buttons go on working.
extension CartRowTests {
    /// The shirt in the cart with a mark, chosen or not, and the app's Save for later and Remove.
    static func marked(_ isSelected: Binding<Bool>, removed: @escaping () -> Void = {}) -> some View {
        CartRow(shirt, quantity: .constant(1), isSelected: isSelected, onSaveForLater: {}, onRemove: removed)
            .frame(width: 360)
    }

    @Test("In the cart, a line people choose has a checkbox of its own, named by its title, selected while chosen")
    func markNamedByTitle() throws {
        let unticked = CartRowLook.markAccessibility(title: Self.shirt.title, isSelected: false)
        let ticked = CartRowLook.markAccessibility(title: Self.shirt.title, isSelected: true)
        #expect(AccessibilityWords(unticked).label == "Cotton shirt", "the line's own title, no word of the kit's")
        #expect(unticked.traits == .isToggle)
        #expect(ticked.traits == [.isToggle, .isSelected])
        #expect(unticked.activation != nil, "activating it chooses the line, as a tap does")
        #expect(unticked.activation == ticked.activation, "one action, which turns over what the app holds then")
        #expect(AppliedAccessibilityReading.values(in: Self.marked(.constant(false))).contains(unticked))
        #expect(AppliedAccessibilityReading.values(in: Self.marked(.constant(true))).contains(ticked))
    }

    /// Twice on one drawing, as a second activation can come before the row draws again: each turns over what the app
    /// holds when it runs, never what the row last drew.
    @Test("Activating the checkbox chooses the line, then unchooses it, each written at info with the line redacted")
    func markChooses() throws {
        let log = ComponentLog()
        let isSelected = HeldValue(false)
        let drawn = DrawnAccessibility(Self.marked(isSelected.binding).log(log.log))
        try drawn.activate { $0.traits.contains(.isToggle) }
        #expect(isSelected.value, "chosen")
        try drawn.activate { $0.traits.contains(.isToggle) }
        #expect(!isSelected.value, "unchosen")
        let own = log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        #expect(own == [
            Written(.debug, "priceChangedShown direction=down"),
            Written(.info, "chosen isOn=true item=<redacted>"),
            Written(.info, "chosen isOn=false item=<redacted>")
        ])
        #expect(!log.written.contains { $0.message.contains("Cotton") || $0.message.contains("line-1") })
    }

    /// A choice group's row, where an order's lines are chosen, makes the whole line one target, which turns its own
    /// controls off: in the cart the stepper and the buttons have to go on working beside the mark.
    @Test("The checkbox leaves the row a group whose stepper and buttons still work")
    func markLeavesControls() throws {
        var removed = 0
        let quantity = HeldValue(1)
        let drawn = DrawnAccessibility(
            CartRow(
                Self.shirt,
                quantity: quantity.binding,
                isSelected: .constant(true),
                onSaveForLater: {},
                onRemove: { removed += 1 }
            )
            .frame(width: 360)
        )
        let groups = drawn.applied.filter { $0 == CartRowLook.rowAccessibility }.count
        #expect(groups == 2, "the row's group, the stepper's")
        #expect(!drawn.applied.contains(SelectableRowLook.accessibility(isSelecting: true, isSelected: true)))
        let buttons = drawn.applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count
        let plain = AppliedAccessibilityReading.values(
            in: CartRow(Self.shirt, quantity: .constant(1), onSaveForLater: {}, onRemove: {}).frame(width: 360)
        )
        #expect(buttons == plain.filter { $0 == ButtonChromeLook.labelAccessibility }.count + 1, "and the mark's")
        try drawn.adjust(.increment)
        #expect(quantity.value == 2)
        try drawn.performAction(named: "Remove")
        #expect(removed == 1)
    }

    @Test("VoiceOver reads the words first, then the checkbox, then the stepper and buttons, and a failed photo last")
    func markReadingOrder() {
        let mark = CartRowLook.markAccessibility(title: Self.shirt.title, isSelected: false)
        #expect(CartRowLook.wordsAccessibility.sortPriority > mark.sortPriority)
        #expect(mark.sortPriority > 0, "before the controls drawn after it, which keep the default")
        #expect(CartRowLook.photoAccessibility(.failed, isOrdered: false).sortPriority < 0)
    }

    @Test("Without a binding, a line in the cart has no checkbox, and nothing to choose")
    func noMarkWithoutBinding() {
        let values = AppliedAccessibilityReading.values(
            in: CartRow(Self.shirt, quantity: .constant(1), onSaveForLater: {}, onRemove: {}).frame(width: 360)
        )
        #expect(!values.contains { $0.traits.contains(.isToggle) })
    }

    @Test(
        "With its checkbox, the title starts at the leading edge, in either direction",
        arguments: ComponentDirection.directions
    )
    func markDirection(direction: LayoutDirection) throws {
        var line = Self.shirt
        line.title = ComponentDirection.probe(ComponentDirection.red)
        for family in [Theme.Family.solid, .outlined] {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: CartRow(line, quantity: .constant(1), isSelected: .constant(true), onRemove: {}).frame(width: 360),
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "With its checkbox, chosen or not, it draws whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func markDraws(family: Theme.Family, direction: LayoutDirection) throws {
        // Padded, as the cart's own, so an elevated card's shadow stays inside the frame.
        let rows = VStack(spacing: 8) {
            Self.marked(.constant(true))
            Self.marked(.constant(false))
        }
        .padding(20)
        try ComponentDirection.expectDraws(rows, width: 400, height: 460, family: family, direction: direction)
    }

    @Test(
        "With its checkbox, at the largest text size it fits a narrow phone",
        arguments: ScriptRenderingTests.textSizes
    )
    func markLargest(textSize: DynamicTypeSize) throws {
        let row = CartRow(
            Self.shirt,
            quantity: .constant(1),
            isSelected: .constant(true),
            onSaveForLater: {},
            onRemove: {}
        )
        try ComponentScripts.expectInside(row, textSize: textSize, width: ComponentScripts.narrowWidth)
    }
}
