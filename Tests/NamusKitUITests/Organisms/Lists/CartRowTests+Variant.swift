import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Changing a line's options from the cart, such as its colour or its size: where the app lets people, the options
/// show as a chip after the row's words, which tells the app to show the choices.
extension CartRowTests {
    /// The shirt in the cart whose options people can change, with the app's Save for later and Remove.
    static func changeable(
        _ line: CartLine = shirt,
        isSelected: Binding<Bool>? = nil,
        onChangeVariant: @escaping () -> Void = {}
    ) -> some View {
        CartRow(
            line,
            quantity: .constant(1),
            isSelected: isSelected,
            onChangeVariant: onChangeVariant,
            onSaveForLater: {},
            onRemove: {}
        )
        .frame(width: 360)
    }

    /// The options chip of the shirt, as VoiceOver hears it.
    static var shirtChip: ViewAccessibility {
        CartRowLook.variantAccessibility(details: Text(verbatim: "Indigo, M"))
    }

    @Test("The options show as a chip only where the app lets people change them and the line has some")
    func variantChipShown() {
        let details = Text(verbatim: "Indigo, M")
        #expect(CartRowLook.variantChip(details: details, changesVariant: true) == details)
        #expect(CartRowLook.variantChip(details: details, changesVariant: false) == nil, "the words show them")
        #expect(CartRowLook.variantChip(details: nil, changesVariant: true) == nil, "no options to change")
    }

    @Test("VoiceOver reads the chip as a button named by the options, says it changes them, after the checkbox")
    func variantChipAccessibility() {
        let words = AccessibilityWords(Self.shirtChip)
        #expect(words.label == "Indigo, M", "the line's own options")
        #expect(words.hint == "Changes the options")
        #expect(words.inputLabels == ["Indigo, M"], "Voice Control answers to the options")
        #expect(Self.shirtChip.traits.isEmpty, "a button, as the system reads one")
        #expect(Self.shirtChip.activation != nil, "activating it asks for the choices, as a tap does")
        #expect(Self.shirtChip.minimumHitSide == nil, "its label takes taps over the minimum, as a button's")
        let mark = CartRowLook.markAccessibility(title: Self.shirt.title, isSelected: true)
        #expect(Self.shirtChip.sortPriority < mark.sortPriority, "read after the checkbox")
        #expect(Self.shirtChip.sortPriority == 0, "the first control drawn after the words, before the stepper")
    }

    @Test("Activating the chip tells the app once, written at info with the line redacted, never its options")
    func variantChipActivates() throws {
        let log = ComponentLog()
        var changed = 0
        let drawn = DrawnAccessibility(Self.changeable { changed += 1 }.log(log.log))
        #expect(drawn.applied.contains(Self.shirtChip))
        #expect(drawn.applied.contains(CartRowLook.wordsAccessibility))
        try drawn.activate(named: "Indigo, M")
        #expect(changed == 1)
        let own = log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        #expect(own == [
            Written(.debug, "priceChangedShown direction=down"),
            Written(.info, "variantTapped item=<redacted>")
        ])
        #expect(!log.written.contains {
            $0.message.contains("Indigo") || $0.message.contains("Cotton") || $0.message.contains("line-1")
        })
    }

    @Test("Asking to change the options is written at info with the line redacted, then tells the app")
    func variantEvents() {
        let log = ComponentLog()
        var changed = 0
        CartRowLook.changeVariant(id: "line-1", events: CartRowEvents(log: log.log)) { changed += 1 }
        #expect(changed == 1)
        #expect(log.written == [Written(.info, "variantTapped item=<redacted>")])
    }

    /// The words leave out the options their chip shows, so VoiceOver reads them once, as the chip. Each place the
    /// options are drawn is a run of rows in their colour: the chip draws them in its own weight, so the place is
    /// counted, not the pixels, which differ between the chip's weight and the words'.
    @Test("The options are drawn once: in their chip where the app lets people change them, else among the words")
    func variantDrawnOnce() throws {
        var line = Self.shirt
        line.details = ComponentDirection.probe(ComponentDirection.red)
        func places(in row: some View) throws -> Int {
            let pixels = try ComponentDirection.draw(row, in: .solid, direction: .leftToRight)
            let rows = pixels.rows(showing: ComponentDirection.red)
            return rows.indices.filter { $0 == rows.startIndex || rows[$0 - 1] != rows[$0] - 1 }.count
        }
        let plain = CartRow(line, quantity: .constant(1), onSaveForLater: {}, onRemove: {}).frame(width: 360)
        #expect(try places(in: plain) == 1, "among the words")
        #expect(try places(in: Self.changeable(line)) == 1, "in the chip, and not among the words as well")
    }

    @Test("VoiceOver reads the options' chip before the stepper, as they're drawn")
    func variantBeforeStepper() throws {
        let values = AppliedAccessibilityReading.values(in: Self.changeable())
        let chip = try #require(values.firstIndex(of: Self.shirtChip), "the chip")
        let stepper = try #require(values.firstIndex { $0.adjustment != nil }, "the stepper")
        #expect(chip < stepper)
    }

    @Test("A sold-out line still offers its options, to choose others in stock, with no stepper")
    func variantChipSoldOut() {
        let values = AppliedAccessibilityReading.values(in: Self.changeable(Self.soldOut))
        #expect(values.contains(Self.shirtChip))
        #expect(!values.contains { $0.adjustment != nil }, "no stepper")
    }

    @Test("Without the app's handler, or without options, there's no chip; with the checkbox, both are there")
    func variantChipAbsent() {
        func hasChip(_ row: some View) -> Bool {
            AppliedAccessibilityReading.values(in: row).contains {
                AccessibilityWords($0).hint == "Changes the options"
            }
        }
        #expect(!hasChip(CartRow(Self.shirt, quantity: .constant(1), onSaveForLater: {}, onRemove: {})))
        var plain = Self.shirt
        plain.details = nil
        #expect(!hasChip(Self.changeable(plain)))
        #expect(!hasChip(CartRow(savedForLater: Self.shirt, onMoveToCart: {}, onRemove: {})))
        #expect(!hasChip(CartRow(choosing: Self.shirt, isSelected: .constant(false))))
        let both = AppliedAccessibilityReading.values(in: Self.changeable(isSelected: .constant(true)))
        #expect(both.contains(Self.shirtChip))
        #expect(both.contains(CartRowLook.markAccessibility(title: Self.shirt.title, isSelected: true)))
    }

    @Test("The chip says what it does in the kit's words")
    func variantWords() {
        #expect(String(localized: CartRowLook.changeVariantHint) == "Changes the options")
    }

    @Test(
        "The options in their chip start at the leading edge, in either direction",
        arguments: ComponentDirection.directions
    )
    func variantDirection(direction: LayoutDirection) throws {
        var line = Self.shirt
        line.details = ComponentDirection.probe(ComponentDirection.red)
        for family in [Theme.Family.solid, .outlined] {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: Self.changeable(line),
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "With its options chip and its checkbox, it draws whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func variantDraws(family: Theme.Family, direction: LayoutDirection) throws {
        // Padded, as the cart's own, so an elevated card's shadow stays inside the frame.
        let rows = VStack(spacing: 8) {
            Self.changeable(isSelected: .constant(true))
            Self.changeable(Self.soldOut)
        }
        .padding(20)
        try ComponentDirection.expectDraws(rows, width: 400, height: 480, family: family, direction: direction)
    }

    @Test(
        "With its options chip and its checkbox, at the largest text size it fits a narrow phone",
        arguments: ScriptRenderingTests.textSizes
    )
    func variantLargest(textSize: DynamicTypeSize) throws {
        let row = CartRow(
            Self.shirt,
            quantity: .constant(1),
            isSelected: .constant(true),
            onChangeVariant: {},
            onSaveForLater: {},
            onRemove: {}
        )
        try ComponentScripts.expectInside(row, textSize: textSize, width: ComponentScripts.narrowWidth)
    }
}
