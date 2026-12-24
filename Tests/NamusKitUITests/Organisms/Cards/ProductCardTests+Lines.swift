import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The price a product card draws, one price, a range or a price per period, and the lines after it: the app's delivery
/// promise, in its compact form, then the app's notes, as many as the card's style keeps room for.
extension ProductCardTests {
    /// The English words of what `card`'s views give VoiceOver, inner views first.
    static func words(_ card: some View) -> [AccessibilityWords] {
        AppliedAccessibilityReading.values(in: card).map(AccessibilityWords.init)
    }

    /// The shirt priced as `pricing`, with the price it sold at before still given.
    static func priced(_ pricing: Pricing) -> ProductSummary {
        var product = shirt
        product.price = pricing
        return product
    }

    @Test(
        "A card draws a range of prices, lowest first, with no price struck beside it or discount, in every style",
        arguments: ProductCardStyle.allCases
    )
    func rangeDrawn(style: ProductCardStyle) throws {
        let range = try #require(Pricing(
            price: Price(amount: 899, currencyCode: "INR"),
            highestPrice: Price(amount: 499, currencyCode: "INR")
        ))
        let words = Self.words(Self.card(Self.priced(range)).productCardStyle(style).frame(width: 340))
        #expect(words.contains { $0.label == "From 499 Indian rupees to 899 Indian rupees" })
        #expect(!words.contains { $0.label?.hasPrefix("Original price") == true }, "a range has no one price to strike")
        #expect(!words.contains { $0.label == "50 percent off" })
    }

    @Test("A card draws a price per period, and a range per period, with the period after the amounts")
    func periodDrawn() throws {
        let rent = Pricing(amount: 15_000, currencyCode: "INR", period: .month)
        let rentWords = Self.words(Self.card(Self.priced(rent)).frame(width: 340))
        #expect(rentWords.contains { $0.label == "15,000 Indian rupees a month" })
        #expect(!rentWords.contains { $0.label?.hasPrefix("Original price") == true })
        let lessons = try #require(Pricing(
            price: Price(amount: 500, currencyCode: "INR"),
            highestPrice: Price(amount: 800, currencyCode: "INR"),
            period: .hour
        ))
        let lessonWords = Self.words(Self.card(Self.priced(lessons)).frame(width: 340))
        #expect(lessonWords.contains { $0.label == "From 500 Indian rupees to 800 Indian rupees an hour" })
    }

    @Test("One price paid once still shows the price it sold at before, struck through, and the discount")
    func singlePriceKeepsItsDiscount() {
        let words = Self.words(Self.card().frame(width: 340))
        #expect(words.contains { $0.label == "499 Indian rupees" })
        #expect(words.contains { $0.label == "Original price 999 Indian rupees" })
        #expect(words.contains { $0.label == "50 percent off" })
    }

    /// The shirt with a delivery the app promises and three notes about its offer.
    static var promised: ProductSummary {
        var product = shirt
        product.delivery = DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery"))
        product.notes = [
            Highlight(Text(verbatim: "Bank offer")),
            Highlight(Text(verbatim: "Exchange offer")),
            Highlight(Text(verbatim: "Gift wrap available"))
        ]
        return product
    }

    /// A delivery the app promises, under its `title`.
    static func promise(_ title: Text) -> DeliveryEstimate {
        DeliveryEstimate(isDeliverable: true, title: title)
    }

    /// The card left out a product's notes and its delivery, which the app gave for the lines after the price. Each of
    /// the first three notes is a probe of its own colour, so a card that drew one note, or drew them out of order,
    /// fails.
    @Test("A list card draws the first three notes, each under the one before, and leaves out the rest")
    func listNotes() throws {
        let (first, second, third, fourth) = (
            ComponentDirection.red, ComponentDirection.blue, InfoTemplateTests.green, InfoTemplateTests.yellow
        )
        var product = Self.shirt
        product.notes = [first, second, third, fourth].map { Highlight(ComponentDirection.probe($0, squares: 1)) }
        let list = try ComponentDirection.draw(
            ProductCard(product, onOpen: {}).productCardStyle(.list).frame(width: 340),
            in: .solid,
            direction: .leftToRight
        )
        for (note, before) in [(second, first), (third, second)] {
            let placement = try PartPlacement.of(
                note,
                against: before,
                in: list,
                direction: .leftToRight,
                tolerance: PartPlacement.textTolerance
            )
            #expect(placement == .below(.leading), "\(note) under \(before)")
        }
        #expect(list.centreColumn(of: fourth) == nil, "no fourth note on a list card")
    }

    @Test(
        "The compact delivery line is drawn on grid and list cards, not compact ones",
        arguments: ProductCardStyle.allCases
    )
    func deliveryDrawn(style: ProductCardStyle) {
        let log = ComponentLog()
        _ = Stage(Self.card(Self.promised).productCardStyle(style).log(log.log))
        let delivery = log.sink.entries.filter { $0.category == DeliveryPromiseLineEvents.category }
        #expect(delivery.isEmpty == (style == .compact), "\(style)")
    }

    @Test(
        "The delivery line comes under the price, then the notes, from the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func linesInOrder(family: Theme.Family, direction: LayoutDirection) throws {
        // The price is the one part left in the primary text colour: the name is a probe, and nothing else shows.
        let price = family.theme.palette(for: .light).primaryText
        let (delivery, note) = (ComponentDirection.red, ComponentDirection.blue)
        let product = ProductSummary(
            id: "p",
            title: ComponentDirection.probe(InfoTemplateTests.yellow),
            price: Pricing(amount: 499, currencyCode: "INR"),
            notes: [Highlight(ComponentDirection.probe(note))],
            delivery: Self.promise(ComponentDirection.probe(delivery)),
            isSponsored: false
        )
        let pixels = try ComponentDirection.draw(
            ProductCard(product, onOpen: {}).productCardStyle(.list).frame(width: 340),
            in: family,
            direction: direction
        )
        let underPrice = try PartPlacement.of(delivery, against: price, in: pixels, direction: direction)
        guard case .below = underPrice else {
            Issue.record("the delivery line isn't under the price: \(underPrice), \(family), \(direction)")
            return
        }
        let notes = try PartPlacement.of(
            note,
            against: delivery,
            in: pixels,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        #expect(notes == .below(.leading), "\(family), \(direction)")
    }

    @Test("A grid card draws the first note alone, and a compact card neither the notes nor the delivery line")
    func linesPerStyle() throws {
        var product = Self.shirt
        product.notes = [
            Highlight(ComponentDirection.probe(ComponentDirection.blue)),
            Highlight(ComponentDirection.probe(ComponentDirection.red))
        ]
        let grid = try ComponentDirection.draw(Self.card(product), in: .solid, direction: .leftToRight)
        #expect(grid.centreColumn(of: ComponentDirection.blue) != nil, "the first note")
        #expect(grid.centreColumn(of: ComponentDirection.red) == nil, "one note on a grid card")
        product.delivery = Self.promise(ComponentDirection.probe(ComponentDirection.red))
        let compact = try ComponentDirection.draw(
            Self.card(product).productCardStyle(.compact),
            in: .solid,
            direction: .leftToRight
        )
        #expect(compact.centreColumn(of: ComponentDirection.blue) == nil, "no notes on a compact card")
        #expect(compact.centreColumn(of: ComponentDirection.red) == nil, "no delivery line on a compact card")
    }

    @Test(
        "Notes and delivery words in Hindi, Tamil and Telugu show inside a list card on a narrow phone at every size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func linesScripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let product = ProductSummary(
            id: "s",
            title: Text(verbatim: sample.label),
            price: Pricing(amount: 499, currencyCode: "INR"),
            notes: [Highlight(Text(verbatim: sample.title)), Highlight(Text(verbatim: sample.title))],
            delivery: DeliveryEstimate(isDeliverable: true, title: Text(verbatim: sample.title)),
            isSponsored: false
        )
        try ComponentScripts.expectInside(
            ProductCard(product, onAdd: {}, onOpen: {}).productCardStyle(.list),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
