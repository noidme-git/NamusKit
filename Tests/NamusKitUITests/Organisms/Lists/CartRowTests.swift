import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CartRowTests {
    /// A shirt in the cart, on sale, three left, cheaper than when it was added.
    static let shirt = CartLine(
        id: "line-1",
        title: Text(verbatim: "Cotton shirt"),
        details: Text(verbatim: "Indigo, M"),
        image: ImageReference(id: "shirt-front"),
        price: Price(amount: 499, currencyCode: "INR"),
        originalPrice: Price(amount: 999, currencyCode: "INR"),
        previousPrice: Price(amount: 599, currencyCode: "INR"),
        stock: .limited(remaining: 3)
    )

    /// The same shirt, sold out, at the price it was added at.
    static var soldOut: CartLine {
        var line = shirt
        line.stock = .outOfStock
        line.previousPrice = nil
        return line
    }

    @Test("In the cart it offers saving for later where the app does, and removing; saved, moving to the cart")
    func offers() {
        #expect(CartRowLook.offers(isSaved: false, savesForLater: true, canBuy: true) == [.saveForLater, .remove])
        #expect(CartRowLook.offers(isSaved: false, savesForLater: false, canBuy: true) == [.remove])
        #expect(CartRowLook.offers(isSaved: false, savesForLater: true, canBuy: false) == [.saveForLater, .remove])
        #expect(CartRowLook.offers(isSaved: true, savesForLater: false, canBuy: true) == [.moveToCart, .remove])
        #expect(CartRowLook.offers(isSaved: true, savesForLater: false, canBuy: false) == [.remove], "nothing to buy")
    }

    /// Each price is for one of the product: a line of two at an unchanged price read "Price went up", with the
    /// price for two compared with the price of one when it was added.
    @Test("A line of two at the price it was added at shows no change and writes none")
    func pricePerItem() {
        let log = ComponentLog()
        var line = Self.shirt
        line.stock = .inStock
        line.previousPrice = line.price
        #expect(CartRowLook.priceChange(of: line) == nil)
        let stage = Stage(CartRow(line, quantity: .constant(2)) {}.frame(width: 360).log(log.log))
        stage.show(CartRow(line, quantity: .constant(2)) {}.frame(width: 360).log(log.log))
        #expect(!log.written.contains { $0.message.hasPrefix("priceChangedShown") })
        func changeWords(_ line: CartLine) -> [String] {
            AppliedAccessibilityReading.values(in: CartRow(line, quantity: .constant(2)) {}.frame(width: 360))
                .compactMap { AccessibilityWords($0).label }
                .filter { $0.hasPrefix("Price dropped") || $0.hasPrefix("Price went up") }
        }
        #expect(changeWords(line).isEmpty)
        line.previousPrice = Price(amount: 599, currencyCode: "INR")
        #expect(changeWords(line).count == 1, "one that did change shows")
    }

    /// The stepper showed a quantity above the stock as the stock, so the row read 3 while the app ordered 5.
    @Test("A quantity above what's left shows as the app holds it, with no plus, and only goes down")
    func quantityAboveStock() throws {
        let quantity = HeldValue(5)
        let drawn = DrawnAccessibility(CartRow(Self.shirt, quantity: quantity.binding) {}.frame(width: 360))
        let number = try #require(drawn.applied.first { $0.adjustment != nil })
        #expect(AccessibilityWords(number).value == "5")
        try drawn.adjust(.increment)
        #expect(quantity.value == 5, "no more than the app holds")
        try drawn.adjust(.decrement)
        #expect(quantity.value == 4)
    }

    @Test("A price that dropped or went up since the line was added shows; the same, or another currency, doesn't")
    func priceChange() {
        var line = Self.shirt
        #expect(CartRowLook.priceChange(of: line) == .dropped(from: Price(amount: 599, currencyCode: "INR")))
        line.previousPrice = Price(amount: 399, currencyCode: "INR")
        #expect(CartRowLook.priceChange(of: line) == .rose(from: Price(amount: 399, currencyCode: "INR")))
        line.previousPrice = Price(amount: 499, currencyCode: "INR")
        #expect(CartRowLook.priceChange(of: line) == nil, "unchanged")
        line.previousPrice = Price(amount: 5, currencyCode: "USD")
        #expect(CartRowLook.priceChange(of: line) == nil, "not comparable")
        line.previousPrice = nil
        #expect(CartRowLook.priceChange(of: line) == nil)
        line.previousPrice = Price(amount: 599, currencyCode: "INR")
        line.price = nil
        #expect(CartRowLook.priceChange(of: line) == nil, "no price to compare")
    }

    /// The raw amounts were compared: a line added at 19.99 that came through a `Double`, 19.98999999999999488, read
    /// "Price went up from ₹19.99" beside a price of ₹19.99 written exactly.
    @Test("A price that came through a Double hasn't changed from the same price written exactly; a real change shows")
    func priceChangeFromDouble() throws {
        let exact = Price(amount: try #require(Decimal(string: "19.99")), currencyCode: "INR")
        let throughDouble = Price(amount: Decimal(19.99), currencyCode: "INR")
        var line = Self.shirt
        line.price = exact
        line.previousPrice = throughDouble
        #expect(CartRowLook.priceChange(of: line) == nil, "added through a Double")
        line.price = throughDouble
        line.previousPrice = exact
        #expect(CartRowLook.priceChange(of: line) == nil, "priced through a Double")
        let lower = Price(amount: Decimal(17.49), currencyCode: "INR")
        line.previousPrice = lower
        #expect(CartRowLook.priceChange(of: line) == .rose(from: lower))
        line.price = lower
        line.previousPrice = throughDouble
        #expect(CartRowLook.priceChange(of: line) == .dropped(from: throughDouble))
    }

    @Test("VoiceOver reads the row as a group, its words as one element with no actions, and the price change in words")
    func accessibilityWords() throws {
        #expect(CartRowLook.rowAccessibility.element == .container)
        #expect(CartRowLook.wordsAccessibility.element == .combined)
        #expect(CartRowLook.wordsAccessibility.actions.isEmpty, "the buttons are their own")
        let earlier = Price(amount: 599, currencyCode: "INR")
        let droppedWords = AccessibilityWords(CartRowLook.priceChangeAccessibility(.dropped(from: earlier)))
        let dropped = try #require(droppedWords.label)
        #expect(dropped.contains("dropped") && dropped.contains("599") && dropped.contains("rupees"), "\(dropped)")
        let lower = Price(amount: 399, currencyCode: "INR")
        let rose = try #require(AccessibilityWords(CartRowLook.priceChangeAccessibility(.rose(from: lower))).label)
        #expect(rose.contains("went up") && rose.contains("399"), "\(rose)")
    }

    /// The row hid its buttons and offered them only as the words' actions, so touch found nothing on them, and
    /// Voice Control couldn't name them.
    @Test("As drawn, the row is a group: its words, the stepper, then each button as its own element, never hidden")
    func drawnElements() {
        func values(_ row: CartRow) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(in: row.frame(width: 360))
        }
        let both = values(CartRow(Self.shirt, quantity: .constant(1), onSaveForLater: {}, onRemove: {}))
        let removeOnly = values(CartRow(Self.shirt, quantity: .constant(1), onRemove: {}))
        func count(_ accessibility: ViewAccessibility, in values: [ViewAccessibility]) -> Int {
            values.filter { $0 == accessibility }.count
        }
        #expect(count(.hidden, in: both) == count(.hidden, in: removeOnly), "Save for Later isn't hidden")
        let control = ButtonChromeLook.labelAccessibility
        #expect(count(control, in: both) == count(control, in: removeOnly) + 1, "it's a button of its own")
        #expect(both.contains(CartRowLook.wordsAccessibility))
        #expect(count(CartRowLook.rowAccessibility, in: both) == 2, "the row's group, and the stepper's in it")
        let names = both.flatMap(\.actions).map(\.name.spokenEnglish)
        #expect(!names.contains("Save for Later") && !names.contains("Move to Cart"), "\(names)")
    }

    @Test("The stepper's Remove, as drawn, removes the line and writes it once")
    func drawnRemove() throws {
        let log = ComponentLog()
        var removed = 0
        let drawn = DrawnAccessibility(
            CartRow(Self.shirt, quantity: .constant(1), onSaveForLater: {}, onRemove: { removed += 1 })
                .frame(width: 360)
                .log(log.log)
        )
        try drawn.performAction(named: "Remove")
        #expect(removed == 1)
        let own = log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        #expect(own == [
            Written(.debug, "priceChangedShown direction=down"),
            Written(.info, "removed item=<redacted>")
        ])
        #expect(throws: DrawnAccessibility.Missing.self) { try drawn.performAction(named: "Save for Later") }
    }

    @Test("A saved line, as drawn, is a group with its words and its buttons, and no stepper")
    func drawnSaved() {
        let values = AppliedAccessibilityReading.values(
            in: CartRow(savedForLater: Self.shirt, onMoveToCart: {}, onRemove: {}).frame(width: 360)
        )
        #expect(values.contains(CartRowLook.wordsAccessibility))
        #expect(values.filter { $0 == CartRowLook.rowAccessibility }.count == 1, "the row's group alone")
        #expect(!values.contains { $0.adjustment != nil }, "no stepper")
    }

    @Test("Saving, moving and removing are written at info with the line redacted; never its words or identifier")
    func events() {
        let log = ComponentLog()
        let events = CartRowEvents(log: log.log)
        var ran = 0
        CartRowLook.run(.saveForLater, id: "line-1", events: events) { ran += 1 }
        CartRowLook.run(.moveToCart, id: "line-1", events: events) { ran += 1 }
        CartRowLook.run(.remove, id: "line-1", events: events) { ran += 1 }
        CartRowLook.run(.remove, id: "line-1", events: events, handler: nil)
        #expect(ran == 3)
        #expect(log.written == [
            Written(.info, "savedForLater item=<redacted>"),
            Written(.info, "movedToCart item=<redacted>"),
            Written(.info, "removed item=<redacted>")
        ], "an action the app didn't give writes nothing")
        #expect(!log.written.contains { $0.message.contains("line-1") })
    }

    @Test("Drawn, a line that can't be bought writes a warning once, and a changed price at debug, with its direction")
    func shown() {
        let log = ComponentLog()
        let stage = Stage(CartRow(Self.soldOut, quantity: .constant(1)) {}.frame(width: 360).log(log.log))
        stage.show(CartRow(Self.soldOut, quantity: .constant(2)) {}.frame(width: 360).log(log.log))
        var own: [Written] {
            log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        }
        #expect(own == [Written(.warning, "outOfStockShown status=outOfStock")])
        var risen = Self.soldOut
        risen.stock = .inStock
        risen.previousPrice = Price(amount: 399, currencyCode: "INR")
        stage.show(CartRow(risen, quantity: .constant(2)) {}.frame(width: 360).log(log.log))
        #expect(own.last == Written(.debug, "priceChangedShown direction=up"))
        #expect(!log.written.contains { $0.message.contains("Cotton") || $0.message.contains("line-1") })
    }

    @Test("Its words are the kit's: Save for Later, Move to Cart, Remove, and the price's change")
    func words() {
        #expect(String(localized: CartRowLook.saveForLater) == "Save for Later")
        #expect(String(localized: CartRowLook.moveToCart) == "Move to Cart")
        #expect(String(localized: KitWords.removeLine) == "Remove")
        let style = Decimal.FormatStyle.Currency(code: "INR", locale: Locale(identifier: "en_IN"))
        let dropped = String(localized: CartRowLook.priceChangeWords(
            .dropped(from: Price(amount: 599, currencyCode: "INR")),
            style: style.precision(.fractionLength(0))
        ))
        #expect(dropped.hasPrefix("Price dropped from ") && dropped.contains("599"), "\(dropped)")
        let rose = String(localized: CartRowLook.priceChangeWords(
            .rose(from: Price(amount: 399, currencyCode: "INR")),
            style: style.precision(.fractionLength(0))
        ))
        #expect(rose.hasPrefix("Price went up from ") && rose.contains("399"), "\(rose)")
    }

    @Test(
        "The title starts at the leading edge, in the cart and saved for later, in every theme",
        arguments: [false, true], ComponentDirection.directions
    )
    func rightToLeft(isSaved: Bool, direction: LayoutDirection) throws {
        var line = Self.shirt
        line.title = ComponentDirection.probe(ComponentDirection.red)
        for family in [Theme.Family.solid, .outlined] {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: Group {
                    if isSaved {
                        CartRow(savedForLater: line, onMoveToCart: {}, onRemove: {})
                    } else {
                        CartRow(line, quantity: .constant(1), onSaveForLater: {}, onRemove: {})
                    }
                }
                .frame(width: 360),
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "The title in each script shows whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // Two lines at the default size, by design, which iOS's text fills with less than the long title on a narrow
        // phone: the short label there, and the long title at the largest sizes, where the title takes every line.
        let words = textSize.isAccessibilitySize ? sample.title : sample.label
        try ComponentScripts.checkNarrowTitle(words, textSize: textSize) { title in
            CartRow(CartLine(id: "l", title: title, price: nil), quantity: .constant(1)) {}
        }
    }

    @Test("Its photo's side and its spacing come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = CartRowMetrics(CartRowTokens(), in: theme)
        #expect(standard.imageSide == theme.sizes.ringDiameter(.large))
        #expect(standard.spacing == theme.spacing.xSmall)
        #expect(standard.padding == theme.spacing.small)
        let custom = CartRowMetrics(CartRowTokens(imageSide: 80, spacing: 6, padding: 10), in: theme)
        #expect(custom.imageSide == TokenSafety.length((80 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.padding == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
