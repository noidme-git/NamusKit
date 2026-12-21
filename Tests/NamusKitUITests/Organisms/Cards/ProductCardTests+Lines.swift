import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The lines a product card draws after its price: the app's delivery promise, in its compact form, then the app's
/// notes, as many as the card's style keeps room for.
extension ProductCardTests {
    /// The shirt with a delivery the app promises and three notes about its offer.
    static var promised: ProductSummary {
        var product = shirt
        product.delivery = DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery"))
        product.notes = [
            Highlight(Text(verbatim: "Bank offer")),
            Highlight(Text(verbatim: "Exchange offer")),
            Highlight(Text(verbatim: "1K+ bought in the past month"))
        ]
        return product
    }

    /// A delivery the app promises, under its `title`.
    static func promise(_ title: Text) -> DeliveryEstimate {
        DeliveryEstimate(isDeliverable: true, title: title)
    }

    /// The card left out a product's notes and its delivery, which the app gave for the lines after the price.
    @Test("A list card draws three notes and leaves out the rest, in the order the app gave them")
    func listNotes() throws {
        var product = Self.shirt
        product.notes = [
            Highlight(ComponentDirection.probe(ComponentDirection.blue, squares: 1)),
            Highlight(ComponentDirection.probe(ComponentDirection.blue, squares: 1)),
            Highlight(ComponentDirection.probe(ComponentDirection.blue, squares: 1)),
            Highlight(ComponentDirection.probe(ComponentDirection.red))
        ]
        let list = try ComponentDirection.draw(
            ProductCard(product, onOpen: {}).productCardStyle(.list).frame(width: 340),
            in: .solid,
            direction: .leftToRight
        )
        #expect(list.centreColumn(of: ComponentDirection.blue) != nil, "the first three")
        #expect(list.centreColumn(of: ComponentDirection.red) == nil, "no fourth note on a list card")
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
        "The delivery line, then the notes, come after the price from the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func linesInOrder(family: Theme.Family, direction: LayoutDirection) throws {
        var product = Self.shirt
        product.delivery = Self.promise(ComponentDirection.probe(ComponentDirection.red))
        product.notes = [Highlight(ComponentDirection.probe(ComponentDirection.blue))]
        let pixels = try ComponentDirection.draw(
            ProductCard(product, onOpen: {}).productCardStyle(.list).frame(width: 340),
            in: family,
            direction: direction
        )
        let placement = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: pixels,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        #expect(placement == .below(.leading), "\(family), \(direction)")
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
            price: Price(amount: 499, currencyCode: "INR"),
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
