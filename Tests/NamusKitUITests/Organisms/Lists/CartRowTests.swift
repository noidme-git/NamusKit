import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CartRowTests {
    typealias Written = LogCoverageTests.Written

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

    @Test("Its quantity runs from one to the app's limit, or to the stock left, and stops where it can't be bought")
    func quantityRange() {
        var line = Self.shirt
        #expect(CartRowLook.quantityRange(for: line) == 1...3, "three left")
        line.stock = .inStock
        #expect(CartRowLook.quantityRange(for: line) == 1...10, "the default limit")
        line.maximumQuantity = 2
        #expect(CartRowLook.quantityRange(for: line) == 1...2)
        line.maximumQuantity = 0
        #expect(CartRowLook.quantityRange(for: line) == 1...1, "a line in the cart holds one at least")
        line.stock = .limited(remaining: 0)
        #expect(CartRowLook.quantityRange(for: line) == nil, "none left")
        line.stock = .unavailableHere
        #expect(CartRowLook.quantityRange(for: line) == nil)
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

    @Test("VoiceOver reads its words as one element, with its actions by name, and the price change in words")
    func accessibilityWords() throws {
        let inCart = AccessibilityWords(CartRowLook.accessibility(offers: [.saveForLater, .remove]))
        #expect(inCart.actionNames == ["Save for later", "Remove"])
        #expect(CartRowLook.accessibility(offers: []).element == .combined)
        let saved = AccessibilityWords(CartRowLook.accessibility(offers: [.moveToCart, .remove]))
        #expect(saved.actionNames == ["Move to cart", "Remove"])
        let earlier = Price(amount: 599, currencyCode: "INR")
        let droppedWords = AccessibilityWords(CartRowLook.priceChangeAccessibility(.dropped(from: earlier)))
        let dropped = try #require(droppedWords.label)
        #expect(dropped.contains("dropped") && dropped.contains("599") && dropped.contains("rupees"), "\(dropped)")
        let lower = Price(amount: 399, currencyCode: "INR")
        let rose = try #require(AccessibilityWords(CartRowLook.priceChangeAccessibility(.rose(from: lower))).label)
        #expect(rose.contains("went up") && rose.contains("399"), "\(rose)")
    }

    @Test("The row, as drawn, offers its actions; running one does what the app gave and writes it")
    func drawnActions() throws {
        let log = ComponentLog()
        var removed = 0
        var saved = 0
        let drawn = DrawnAccessibility(
            CartRow(Self.shirt, quantity: .constant(1), onSaveForLater: { saved += 1 }, onRemove: { removed += 1 })
                .frame(width: 360)
                .log(log.log)
        )
        try drawn.performAction(named: "Save for later")
        try drawn.performAction(named: "Remove")
        #expect(saved == 1)
        #expect(removed == 1)
        let own = log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        #expect(own == [
            Written(.debug, "priceChangedShown direction=down"),
            Written(.info, "savedForLater item=<redacted> source=accessibility"),
            Written(.info, "removed item=<redacted> source=accessibility")
        ])
    }

    @Test("A saved line offers moving it to the cart, as drawn, and not saving it again")
    func drawnSaved() throws {
        var moved = 0
        let drawn = DrawnAccessibility(
            CartRow(savedForLater: Self.shirt, onMoveToCart: { moved += 1 }, onRemove: {}).frame(width: 360)
        )
        try drawn.performAction(named: "Move to cart")
        #expect(moved == 1)
        #expect(throws: DrawnAccessibility.Missing.self) { try drawn.performAction(named: "Save for later") }
    }

    @Test("Saving, moving and removing are written at info with the line redacted; never its words or identifier")
    func events() {
        let log = ComponentLog()
        let events = CartRowEvents(log: log.log)
        var ran = 0
        CartRowLook.run(.saveForLater, id: "line-1", from: .control, events: events) { ran += 1 }
        CartRowLook.run(.moveToCart, id: "line-1", from: .accessibility, events: events) { ran += 1 }
        CartRowLook.run(.remove, id: "line-1", from: .control, events: events) { ran += 1 }
        CartRowLook.run(.remove, id: "line-1", from: .control, events: events, handler: nil)
        #expect(ran == 3)
        #expect(log.written == [
            Written(.info, "savedForLater item=<redacted> source=control"),
            Written(.info, "movedToCart item=<redacted> source=accessibility"),
            Written(.info, "removed item=<redacted> source=control")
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

    @Test("Its words are the kit's: Save for later, Move to cart, Remove, and the price's change")
    func words() {
        #expect(String(localized: CartRowLook.saveForLater) == "Save for later")
        #expect(String(localized: CartRowLook.moveToCart) == "Move to cart")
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
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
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
