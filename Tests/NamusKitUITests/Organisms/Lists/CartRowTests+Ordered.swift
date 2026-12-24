import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A line of an order: what was bought and nothing more, alone or as the content of a choice group's row, where a
/// person chooses the lines to return.
extension CartRowTests {
    /// Why the trousers can't be returned, in the app's words.
    static let closed = Text(verbatim: "Return window closed on 3 Dec")

    /// Trousers bought in the shirt's order.
    static let trousers = CartLine(
        id: "line-2",
        title: Text(verbatim: "Linen trousers"),
        details: Text(verbatim: "Sand, 32"),
        image: ImageReference(id: "trousers-front"),
        price: Price(amount: 1_299, currencyCode: "INR")
    )

    /// The shirt sold out since, and cheaper than when it was bought: the cart would say both.
    static var soldOutCheaper: CartLine {
        var line = Self.soldOut
        line.previousPrice = Price(amount: 599, currencyCode: "INR")
        return line
    }

    /// `view` drawn in the solid theme, light, at two pixels a point.
    static func pixels(_ view: some View) throws -> Pixels {
        let drawn = view.theme(.solid).environment(\.colorScheme, .light)
        return try #require(OffscreenDrawing.image(of: drawn, scale: 2).flatMap(Pixels.init))
    }

    @Test("A line of an order reads as its words, one element: no stepper, no buttons, no price change, no group")
    func orderedReading() {
        let values = AppliedAccessibilityReading.values(in: CartRow(Self.soldOutCheaper).frame(width: 360))
        #expect(values.contains(CartRowLook.wordsAccessibility))
        #expect(!values.contains { $0.adjustment != nil }, "no stepper")
        #expect(!values.contains(ButtonChromeLook.labelAccessibility), "no buttons")
        #expect(!values.contains(CartRowLook.rowAccessibility), "one element, not a group of controls")
        let words = values.compactMap { AccessibilityWords($0).label }
        #expect(!words.contains { $0.hasPrefix("Price dropped") }, "\(words)")
    }

    /// The test before only looked at the log, so a row that showed "Out of stock" under a line already bought passed.
    @Test("A sold-out line of an order shows no stock: none of the danger ink its words are drawn in")
    func orderedShowsNoStock() throws {
        let danger = Theme.solid.palette(for: .light).danger.text
        let stock = try Self.pixels(StockStatusText(.outOfStock).padding(4))
        #expect(stock.count(of: danger, inColumns: 0..<stock.width) > 0, "the words, drawn alone, are in danger's ink")
        let ordered = try Self.pixels(CartRow(Self.soldOut).frame(width: 360))
        #expect(ordered.count(of: danger, inColumns: 0..<ordered.width) == 0)
    }

    @Test("A line of an order draws no card of its own: nothing at its trailing edge, where the cart's card is")
    func orderedHasNoCard() throws {
        func trailingInk(_ pixels: Pixels) -> Int {
            let rows = pixels.height / 4..<pixels.height * 3 / 4
            return rows.reduce(0) { total, row in
                total + (pixels.width - 8..<pixels.width - 2).count { pixels.colour(column: $0, row: row).alpha > 0 }
            }
        }
        let cart = try Self.pixels(CartRow(Self.shirt, quantity: .constant(1)) {}.frame(width: 360))
        #expect(trailingInk(cart) > 0, "the cart's card fills its edge")
        #expect(try trailingInk(Self.pixels(CartRow(Self.shirt).frame(width: 360))) == 0)
    }

    @Test("A line of an order writes nothing as it shows, sold out and cheaper though it is")
    func orderedWritesNothing() {
        let log = ComponentLog()
        _ = Stage(CartRow(Self.soldOutCheaper).frame(width: 360).log(log.log))
        #expect(!log.sink.entries.contains { $0.category == CartRowEvents.category })
    }

    /// The lines of an order in a group a person chooses the ones to return from, the trousers past their window.
    static func returns(selection: Binding<Set<CartLine.ID>>, log: ComponentLog) -> some View {
        ChoiceGroup(String("Items to return"), options: [Self.shirt, Self.trousers], selection: selection) { line in
            CartRow(line)
        } disabledReason: { line in
            line.id == Self.trousers.id ? Self.closed : nil
        }
        .log(log.log)
    }

    /// Choosing lines was a second way to choose beside the choice group, with its own checkbox, reason and log.
    @Test("In a choice group, a line activates as the group's row and the group writes it; one past its window can't")
    func returnLines() throws {
        let log = ComponentLog()
        let returned = HeldValue(Set<CartLine.ID>())
        let drawn = DrawnAccessibility(Self.returns(selection: returned.binding, log: log).frame(width: 360))
        let closedRow = ChoiceRowLook.accessibility(isSelected: false, index: 1, isTakingTaps: false)
        #expect(drawn.applied.contains(closedRow), "the trousers' row takes no taps and has nothing to activate")
        try drawn.activate { $0 == ChoiceRowLook.accessibility(isSelected: false, index: 0, isTakingTaps: true) }
        #expect(returned.value == [Self.shirt.id])
        #expect(log.written.contains(Written(.info, "chosen index=0")))
        #expect(log.written.contains(Written(.debug, "disabledShown index=1")))
        #expect(!log.sink.entries.contains { $0.category == CartRowEvents.category }, "the line only draws")
        #expect(!log.written.contains { $0.message.contains("line-") || $0.message.contains("Linen") })
    }

    /// The row flipped its view's type when a reason came or went, so its photo started again from nothing and
    /// loaded a second time.
    @Test("A line's photo loads once, though a reason it can't be chosen comes after it shows")
    func reasonKeepsPhoto() async {
        let loader = FakeImageLoader(.image)
        func returns(isClosed: Bool) -> some View {
            ChoiceGroup(String("Items to return"), options: [Self.shirt], selection: .constant(Set<CartLine.ID>())) {
                CartRow($0)
            } disabledReason: { _ in
                isClosed ? Self.closed : nil
            }
            .frame(width: 360)
            .imageLoader(loader)
        }
        let stage = Stage(returns(isClosed: false))
        await settle()
        #expect(loader.pixelSizes.count == 1)
        stage.show(returns(isClosed: true))
        await settle()
        #expect(loader.pixelSizes.count == 1, "\(loader.pixelSizes)")
    }

    /// A failed photo kept its own button that tries again, a button inside the choice group row's button, which took
    /// the row's tap over the photo.
    @Test("In a choice group, a line whose photo fails shows the failed placeholder alone, no button of its own")
    func orderedFailedPhoto() async throws {
        let drawn = DrawnAccessibility(
            Self.returns(selection: .constant([]), log: ComponentLog())
                .frame(width: 360)
                .imageLoader(FakeImageLoader(.failure))
        )
        let failed = ImagePlaceholder.Reason.failed.accessibility(label: nil)
        // The load runs in the photo's task, which a yield lets finish; the next drawing shows how it ended.
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the photo failed")
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "no button inside the row's button")
    }

    @Test("A line of an order starts at the leading edge in either direction", arguments: ComponentDirection.directions)
    func orderedRightToLeft(direction: LayoutDirection) throws {
        var line = Self.shirt
        line.title = ComponentDirection.probe(ComponentDirection.red)
        // Words that reach the trailing edge, so the middle of what's drawn is the row's.
        line.details = Text(verbatim: "Indigo, M, pure cotton, regular fit, long sleeves, two pockets, machine wash")
        for family in [Theme.Family.solid, .outlined] {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: CartRow(line).frame(width: 360),
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "Lines of an order draw whole in every theme, in either direction, alone and in a choice group",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func orderedDirections(family: Theme.Family, direction: LayoutDirection) throws {
        let lines = VStack(spacing: 8) {
            CartRow(Self.shirt)
            Self.returns(selection: .constant([Self.shirt.id]), log: ComponentLog())
        }
        .frame(width: 360)
        .padding(20)
        try ComponentDirection.expectDraws(lines, width: 400, height: 460, family: family, direction: direction)
    }

    /// At the largest text size an order's line puts its words under the photo, against the row's leading edge, where
    /// the first letter of the kit's "Quantity" in Hindi drew a point and a half past the row: only an order's row's
    /// test met it, as a known issue of its own.
    @Test(
        "A line of an order with how many, in each script and its digits, shows inside a narrow phone at every size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func orderedQuantityScripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let price = Price(amount: 499, currencyCode: "INR")
        let titled = CartLine(id: "s", title: Text(verbatim: sample.title), price: price)
        let bare = CartLine(id: "e", title: Text(verbatim: "Cotton shirt"), price: nil)
        for (line, name) in [(titled, "titled, priced"), (bare, "English title, no price")] {
            try ComponentScripts.expectInside(
                CartRow(line, quantity: 3),
                textSize: textSize,
                locale: sample.nativeDigits,
                width: ComponentScripts.narrowWidth,
                name
            )
        }
    }

    @Test("Lines of an order fit a narrow phone at the largest text size", arguments: ScriptRenderingTests.textSizes)
    func orderedLargest(textSize: DynamicTypeSize) throws {
        let lines = VStack(spacing: 8) {
            CartRow(Self.shirt)
            Self.returns(selection: .constant([Self.shirt.id]), log: ComponentLog())
        }
        try ComponentScripts.expectInside(lines, textSize: textSize, width: ComponentScripts.narrowWidth)
    }
}
