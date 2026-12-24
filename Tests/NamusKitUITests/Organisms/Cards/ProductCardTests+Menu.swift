import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A product card with the app's own menu items after its own, and one control of the app's beside its button: what
/// VoiceOver offers and reads, what each item runs and writes, and where the control is drawn.
extension ProductCardTests {
    /// The app's two items, each writing its name to `runs` when chosen.
    static func menuItems(_ runs: MenuRuns) -> [MenuAction] {
        [
            MenuAction(id: "similar", String("Find similar"), systemImage: "square.grid.2x2") {
                runs.names.append("similar")
            },
            MenuAction(id: "hide", String("Hide"), systemImage: "eye.slash") { runs.names.append("hide") }
        ]
    }

    /// The card's menu and VoiceOver's actions held only the card's own, so an app's "Find similar" or "Hide" had no
    /// place on it.
    @Test("VoiceOver offers the app's items after all of the card's own, Try Again among them, each under its title")
    func menuItemActions() {
        let items = Self.menuItems(MenuRuns())
        let plain = ProductCardLook.accessibility(offers: [.save, .add, .explain], isSaved: false, menuItems: items)
        #expect(AccessibilityWords(plain).actionNames == [
            "Save", "Why am I seeing this ad?", "Find similar", "Hide"
        ])
        #expect(plain.actions.last?.action == ViewAccessibility.ActionValue(ProductCardLook.Choice.menuItem("hide")))
        let failed = ProductCardLook.accessibility(
            offers: [.save],
            isSaved: false,
            photo: LoadedImageReading(.failed, of: Self.shirt.image, hasLoader: true),
            menuItems: items
        )
        #expect(AccessibilityWords(failed).actionNames == ["Save", "Try Again", "Find similar", "Hide"])
    }

    @Test("Choosing an item runs it and writes its place in the menu, never its words or the product")
    func choosingMenuItem() throws {
        let runs = MenuRuns()
        let log = ComponentLog()
        let card = ProductCard(Self.shirt, menuItems: Self.menuItems(runs), onOpen: {}).frame(width: 180)
        let drawn = DrawnAccessibility(card.log(log.log))
        try drawn.performAction(named: "Hide")
        try drawn.performAction(named: "Find similar")
        #expect(runs.names == ["hide", "similar"])
        let own = log.sink.entries.filter { $0.category == ProductCardEvents.category && $0.level == .info }
        #expect(own.map(Written.init) == [
            Written(.info, "menuItemChosen index=1"),
            Written(.info, "menuItemChosen index=0")
        ])
        for words in ["Hide", "hide", "similar", "sku-1", "Cotton"] {
            #expect(log.sink.entries.allSatisfy { !$0.message.contains(words) }, "\(words)")
        }
    }

    @Test("An item the menu no longer holds runs nothing and writes nothing")
    func staleMenuItem() {
        let runs = MenuRuns()
        let log = ComponentLog()
        ProductCardLook.run(menuItem: "gone", in: Self.menuItems(runs), events: ProductCardEvents(log: log.log))
        #expect(runs.names.isEmpty)
        #expect(log.sink.entries.isEmpty)
    }

    /// A compare toggle of the app's had nowhere to go but the card's words, a control in the card's one button.
    @Test("The app's accessory is an element of its own, read after the card, which keeps its words and actions")
    func accessoryElement() {
        let compare = ViewAccessibility.reading(.characters("Compare"))
        let card = ProductCard(
            Self.shirt,
            isSaved: .constant(false),
            onAdd: {},
            onExplainSponsored: {},
            onOpen: {},
            accessory: { Text(verbatim: "Compare").viewAccessibility(compare) }
        )
        let applied = AppliedAccessibilityReading.values(in: card.frame(width: 180))
        let own = ProductCardLook.accessibility(offers: [.save, .add, .explain], isSaved: false)
        let cardIndex = applied.firstIndex(of: own)
        let accessoryIndex = applied.firstIndex(of: compare)
        #expect(cardIndex != nil, "the card reads as before")
        #expect(accessoryIndex != nil, "the accessory reads as its own")
        if let cardIndex, let accessoryIndex {
            #expect(accessoryIndex > cardIndex, "after the card")
        }
    }

    @Test(
        "The accessory sits under the card's words, from their leading edge, in every theme and direction",
        arguments: ProductCardStyle.allCases, ComponentDirection.directions
    )
    func accessoryPlaced(style: ProductCardStyle, direction: LayoutDirection) throws {
        var product = Self.shirt
        product.title = ComponentDirection.probe(ComponentDirection.red)
        for family in Theme.Family.allCases {
            let card = ProductCard(
                product,
                isSaved: .constant(false),
                onAdd: {},
                onOpen: {},
                accessory: { ComponentDirection.probe(ComponentDirection.blue) }
            )
            let pixels = try ComponentDirection.draw(
                card.productCardStyle(style).frame(width: style == .list ? 340 : 180),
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
            #expect(placement == .below(.leading), "\(style), \(family), \(direction)")
        }
    }

    /// The plus is the one part drawn in the accent's fill, and the stepper's plus and minus the only ones in its text
    /// colour: the name and the price are words, and the accessory a probe.
    @Test(
        "The cart's control, the plus or the stepper, sits after the accessory on its line, in both directions",
        arguments: ComponentDirection.directions
    )
    func controlBesideAccessory(direction: LayoutDirection) throws {
        let accent = Theme.Family.solid.theme.palette(for: .light).accent
        let product = ProductSummary(
            id: "p",
            title: Text(verbatim: "Shirt"),
            price: Pricing(amount: 499, currencyCode: "INR"),
            isSponsored: false
        )
        for (quantity, control) in [(0, accent.fill), (2, accent.text)] {
            let card = ProductCard(
                product,
                cartQuantity: .constant(quantity),
                onAdd: {},
                onOpen: {},
                accessory: { ComponentDirection.probe(ComponentDirection.blue, squares: 1) }
            )
            let pixels = try ComponentDirection.draw(
                card.productCardStyle(.list).frame(width: 340),
                in: .solid,
                direction: direction
            )
            let placement = try PartPlacement.of(
                control, against: ComponentDirection.blue, in: pixels, direction: direction
            )
            #expect(placement == .after, "\(quantity) in the cart, \(direction)")
        }
    }

    @Test(
        "An accessory's words in Hindi, Tamil and Telugu show inside the card on a narrow phone at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func accessoryScripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let product = ProductSummary(
            id: "s",
            title: Text(verbatim: sample.title),
            price: Pricing(amount: 499, currencyCode: "INR"),
            isSponsored: false
        )
        let card = ProductCard(
            product,
            onAdd: {},
            menuItems: Self.menuItems(MenuRuns()),
            onOpen: {},
            accessory: {
                Toggle(isOn: .constant(false)) {
                    Text(verbatim: sample.label)
                }
                .toggleStyle(.selectionMark)
            }
        )
        try ComponentScripts.expectInside(
            card.productCardStyle(.list),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
