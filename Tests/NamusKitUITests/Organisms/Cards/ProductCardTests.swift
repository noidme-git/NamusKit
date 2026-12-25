import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ProductCardTests {
    /// A sponsored shirt on sale, three left, in six colours.
    static let shirt = ProductSummary(
        id: "sku-1",
        title: Text(verbatim: "Cotton shirt"),
        subtitle: Text(verbatim: "Indigo"),
        image: ImageReference(id: "shirt-front"),
        price: Pricing(amount: 499, currencyCode: "INR"),
        originalPrice: Price(amount: 999, currencyCode: "INR"),
        rating: RatingSummary(average: 4.3, count: 1_204),
        highlights: [Highlight(Text(verbatim: "Bestseller"))],
        stock: .limited(remaining: 3),
        isSponsored: true,
        swatches: [.color(.blue), .color(.red), .color(.green), .color(.black), .color(.white), .color(.gray)]
    )

    /// The same shirt, sold out.
    static var soldOut: ProductSummary {
        var product = shirt
        product.stock = .outOfStock
        return product
    }

    static func card(
        _ product: ProductSummary = shirt,
        isSaved: Binding<Bool>? = .constant(false),
        isInCart: Bool = false,
        onAdd: (() -> Void)? = {},
        onExplain: (() -> Void)? = {},
        onOpen: @escaping () -> Void = {}
    ) -> some View {
        ProductCard(
            product,
            isSaved: isSaved,
            isInCart: isInCart,
            onAdd: onAdd,
            onExplainSponsored: onExplain,
            onOpen: onOpen
        )
        .frame(width: 180)
    }

    @Test("It offers saving or unsaving, adding while it can be bought, and why a sponsored one shows, in that order")
    func offers() {
        #expect(ProductCardLook.offers(isSaved: false, canAdd: true, explains: true) == [.save, .add, .explain])
        #expect(ProductCardLook.offers(isSaved: true, canAdd: false, explains: false) == [.unsave])
        #expect(ProductCardLook.offers(isSaved: nil, canAdd: true, explains: false) == [.add], "no binding, no saving")
        #expect(ProductCardLook.offers(isSaved: nil, canAdd: false, explains: false).isEmpty)
        #expect(ProductCardLook.canAdd(stock: .limited(remaining: 3), isInCart: false, hasAdd: true))
        #expect(!ProductCardLook.canAdd(stock: .outOfStock, isInCart: false, hasAdd: true), "it can't be bought")
        #expect(!ProductCardLook.canAdd(stock: .limited(remaining: 0), isInCart: false, hasAdd: true), "none left")
        #expect(!ProductCardLook.canAdd(stock: .unavailableHere, isInCart: false, hasAdd: true))
        #expect(!ProductCardLook.canAdd(stock: .inStock, isInCart: true, hasAdd: true), "already in the cart")
        #expect(!ProductCardLook.canAdd(stock: .inStock, isInCart: false, hasAdd: false), "the app adds nothing")
    }

    @Test("A card offers adding just what its stock says can be bought now: a pre-order, never what isn't on sale",
          arguments: [
              StockStatus.inStock, .limited(remaining: 3), .limited(remaining: 0), .outOfStock, .unavailableHere,
              .preOrder(shipsOn: nil), .preOrder(shipsOn: StockStatusTests.day), .comingSoon(on: nil),
              .comingSoon(on: StockStatusTests.day)
          ])
    func addsWhatCanBeBought(stock: StockStatus) {
        #expect(ProductCardLook.canAdd(stock: stock, isInCart: false, hasAdd: true) == stock.isAvailable)
    }

    @Test("VoiceOver hears the card as one button: \"Saved\" while it is, and its actions by name, but the plus's")
    func accessibilityWords() {
        let unsaved = ProductCardLook.accessibility(offers: [.save, .add, .explain], isSaved: false)
        #expect(unsaved.actions.map(\.name.spokenEnglish) == ["Save", "Why am I seeing this ad?"])
        #expect(unsaved.value == nil)
        let saved = ProductCardLook.accessibility(offers: [.unsave], isSaved: true)
        #expect(saved.actions.map(\.name.spokenEnglish) == ["Unsave"])
        #expect(saved.value?.spokenEnglish == "Saved")
        #expect(String(localized: ProductCardLook.inCart) == "In cart")
    }

    @Test("The card, as drawn, offers its actions; running one does what the app gave and writes it")
    func drawnActions() throws {
        let log = ComponentLog()
        var added = 0
        var explained = 0
        let isSaved = HeldValue(false)
        let saved = isSaved.binding
        let drawn = DrawnAccessibility(
            Self.card(isSaved: saved, onAdd: { added += 1 }, onExplain: { explained += 1 }).log(log.log)
        )
        try drawn.activate(named: "Add to Cart")
        try drawn.performAction(named: "Save")
        try drawn.performAction(named: "Why am I seeing this ad?")
        #expect(added == 1)
        #expect(isSaved.value)
        #expect(explained == 1)
        let own = log.sink.entries.filter { $0.category == ProductCardEvents.category }.map(Written.init)
        #expect(own == [
            Written(.debug, "appeared item=<redacted>"),
            Written(.info, "quickAdded source=control"),
            Written(.info, "saveToggled isOn=true source=accessibility"),
            Written(.info, "explainTapped source=accessibility")
        ])
    }

    @Test("A card that can't be bought offers no adding, as drawn")
    func soldOutOffersNoAdding() {
        let drawn = DrawnAccessibility(Self.card(Self.soldOut, isSaved: nil, onExplain: nil))
        #expect(throws: DrawnAccessibility.Missing.self) { try drawn.performAction(named: "Add to Cart") }
        #expect(throws: DrawnAccessibility.Missing.self, "no plus") { try drawn.activate(named: "Add to Cart") }
    }

    /// The plus was hidden from VoiceOver, its add offered only among the card's actions, so Voice Control's "Tap Add
    /// to cart", its numbers and Full Keyboard Access found no button by the name it shows.
    @Test("Drawn, the plus is a button of its own, by its name, which Voice Control answers to; no second add")
    func plusIsItsOwnButton() throws {
        func hidden(_ view: some View) -> Int {
            AppliedAccessibilityReading.values(in: view).count(where: \.isHidden)
        }
        let name = Text(ProductCardLook.addToCart)
        let plus = IconButton(name, systemImage: ProductCardLook.addSymbol, style: .primary) {}
        #expect(hidden(Self.card()) - hidden(Self.card(onAdd: nil)) == hidden(plus), "nothing hides the plus")
        let drawn = DrawnAccessibility(Self.card())
        #expect(drawn.applied.contains { $0.inputLabels.map(\.spokenEnglish) == ["Add to Cart"] })
        #expect(throws: DrawnAccessibility.Missing.self, "no second add among the card's actions") {
            try drawn.performAction(named: "Add to Cart")
        }
    }

    @Test("Opening, saving, adding and asking why are written at info; it appears at debug; never its words or id")
    func events() {
        let log = ComponentLog()
        let events = ProductCardEvents(log: log.log)
        var opened = 0
        let isSaved = HeldValue(false)
        let saved = isSaved.binding
        ProductCardLook.open("sku-1", events: events) { opened += 1 }
        ProductCardLook.perform(.save, from: .menu, with: .init(isSaved: saved), events: events)
        ProductCardLook.perform(.unsave, from: .control, with: .init(isSaved: saved), events: events)
        ProductCardLook.perform(.add, from: .control, with: .init(onAdd: {}), events: events)
        ProductCardLook.perform(.explain, from: .menu, with: .init(onExplain: {}), events: events)
        ProductCardLook.perform(.add, from: .menu, with: .init(), events: events)
        #expect(opened == 1)
        #expect(!isSaved.value)
        #expect(log.written == [
            Written(.info, "opened item=<redacted>"),
            Written(.info, "saveToggled isOn=true source=menu"),
            Written(.info, "saveToggled isOn=false source=control"),
            Written(.info, "quickAdded source=control"),
            Written(.info, "explainTapped source=menu")
        ], "an action the app didn't give writes nothing")
        #expect(log.sink.entries.allSatisfy { $0.category == ProductCardEvents.category })
        #expect(!log.written.contains { $0.message.contains("sku-1") })
    }

    @Test("Drawn, it writes that it appeared, once, at debug, with the product redacted")
    func appeared() {
        let log = ComponentLog()
        let stage = Stage(Self.card().log(log.log))
        stage.show(Self.card().log(log.log))
        let own = log.sink.entries.filter { $0.category == ProductCardEvents.category }.map(Written.init)
        #expect(own == [Written(.debug, "appeared item=<redacted>")])
        #expect(!log.written.contains { $0.message.contains("Cotton") || $0.message.contains("sku-1") })
    }

    @Test("It shows up to its tokens' number of swatches and counts the rest, and reads how many there are")
    func swatches() {
        #expect(ProductCardLook.swatchRow(count: 6, maximum: 4) == .init(shown: 4, more: 2))
        #expect(ProductCardLook.swatchRow(count: 3, maximum: 4) == .init(shown: 3, more: 0))
        #expect(ProductCardLook.swatchRow(count: 0, maximum: 4) == .init(shown: 0, more: 0))
        #expect(ProductCardLook.swatchRow(count: 5, maximum: -1) == .init(shown: 0, more: 5), "never below none")
        #expect(String(localized: ProductCardLook.colours(6)) == "6 colours")
        #expect(String(localized: ProductCardLook.colours(1)) == "1 colour")
        #expect(String(localized: KitWords.overflow(2)) == "+2")
    }

    @Test("Its style comes from the environment: a grid card unless a view above says otherwise")
    func style() {
        #expect(EnvironmentValues().productCardStyle == .grid)
        var environment = EnvironmentValues()
        environment.productCardStyle = .list
        #expect(environment.productCardStyle == .list)
        #expect(ProductCardStyle.allCases == [.grid, .list, .compact])
    }

    @Test("Its saved binding writes a person's change before the app sees it")
    func savedBinding() {
        let log = ComponentLog()
        let isSaved = HeldValue(false)
        let saved = ProductCardLook.saved(isSaved.binding, events: ProductCardEvents(log: log.log))
        saved.wrappedValue = true
        #expect(isSaved.value)
        #expect(log.written == [Written(.info, "saveToggled isOn=true source=control")])
    }

    @Test(
        "The title starts at the leading edge, in every style and theme",
        arguments: ProductCardStyle.allCases, ComponentDirection.directions
    )
    func rightToLeft(style: ProductCardStyle, direction: LayoutDirection) throws {
        var product = Self.shirt
        product.title = ComponentDirection.probe(ComponentDirection.red)
        for family in [Theme.Family.solid, .outlined] {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: ProductCard(product, isSaved: .constant(false), onAdd: {}, onOpen: {})
                    .productCardStyle(style)
                    .frame(width: style == .list ? 340 : 180),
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
            ProductCard(ProductSummary(id: "p", title: title, price: nil, isSponsored: false)) {}
                .productCardStyle(.list)
        }
    }

    @Test("Its lengths, its photo's shape and how many swatches it shows come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ProductCardMetrics(ProductCardTokens(), in: theme, textScale: 1)
        #expect(standard.spacing == theme.spacing.xSmall)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.imageAspectRatio == 1)
        #expect(standard.listImageSide == theme.sizes.ringDiameter(.extraLarge))
        #expect(standard.maximumSwatches == 4)
        #expect(standard.saveTone == .accent)
        let custom = ProductCardMetrics(
            ProductCardTokens(
                spacing: 6,
                padding: 10,
                imageAspectRatio: 0.75,
                listImageSide: 72,
                maximumSwatches: 2,
                saveTone: .danger
            ),
            in: theme,
            textScale: 1
        )
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.padding == TokenSafety.length((10 * theme.density.scale).rounded()))
        #expect(custom.imageAspectRatio == 0.75)
        #expect(custom.listImageSide == TokenSafety.length((72 * theme.density.scale).rounded()))
        #expect(custom.maximumSwatches == 2)
        #expect(custom.saveTone == .danger)
        let odd = ProductCardMetrics(
            ProductCardTokens(imageAspectRatio: -1, maximumSwatches: -3),
            in: theme,
            textScale: 1
        )
        #expect(odd.imageAspectRatio == 1, "a shape that can't be drawn keeps the square")
        #expect(odd.maximumSwatches == 0)
    }
}
