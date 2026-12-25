import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A product card that holds the product's quantity in the cart: the plus that becomes a stepper beside the card's
/// button, what VoiceOver reads and offers, what each step writes, and that the card keeps its height as it changes.
extension ProductCardTests {
    /// The card with the app's quantity in the cart.
    static func cartCard(
        _ quantity: Binding<Int>,
        product: ProductSummary = shirt,
        isUpdating: Bool = false,
        onAdd: (() -> Void)? = {}
    ) -> some View {
        ProductCard(
            product,
            isSaved: .constant(false),
            cartQuantity: quantity,
            isUpdatingCart: isUpdating,
            onAdd: onAdd,
            onExplainSponsored: {},
            onOpen: {}
        )
        .frame(width: 180)
    }

    @Test("A product holds up to ten in one order unless the app says otherwise")
    func maximumQuantity() {
        #expect(Self.shirt.maximumQuantity == 10)
        let few = ProductSummary(
            id: "p",
            title: Text(verbatim: "Pen"),
            price: nil,
            isSponsored: false,
            maximumQuantity: 4
        )
        #expect(few.maximumQuantity == 4)
    }

    @Test("In the cart, it offers the stepper's steps after Save, in place of Add, and none while the app updates")
    func cartOffers() {
        let two = ProductCardLook.CartQuantity(quantity: 2, range: 1...10, isUpdating: false)
        #expect(ProductCardLook.offers(isSaved: false, canAdd: false, explains: true, cart: two) == [
            .save, .increaseQuantity, .decreaseQuantity, .explain
        ])
        let one = ProductCardLook.CartQuantity(quantity: 1, range: 1...10, isUpdating: false)
        #expect(ProductCardLook.offers(isSaved: nil, canAdd: false, explains: false, cart: one) == [
            .increaseQuantity, .removeFromCart
        ], "taking the last one away takes it out of the cart")
        let most = ProductCardLook.CartQuantity(quantity: 3, range: 1...3, isUpdating: false)
        #expect(ProductCardLook.offers(isSaved: nil, canAdd: false, explains: false, cart: most) == [
            .decreaseQuantity
        ], "no more than the most")
        let updating = ProductCardLook.CartQuantity(quantity: 2, range: 1...10, isUpdating: true)
        #expect(ProductCardLook.offers(isSaved: nil, canAdd: false, explains: false, cart: updating).isEmpty)
        let names = [ProductCardLook.Action.increaseQuantity, .decreaseQuantity, .removeFromCart].map {
            String(localized: ProductCardLook.name(of: $0))
        }
        #expect(names == ["Increase Quantity", "Decrease Quantity", "Remove"])
    }

    @Test("VoiceOver hears \"In cart\" and how many after \"Saved\", as the card's value")
    func inCartValue() {
        let both = ProductCardLook.accessibility(offers: [], isSaved: true, quantity: 2)
        #expect(both.value?.spokenEnglish == "Saved, In cart, 2")
        let quantity = ProductCardLook.accessibility(offers: [], isSaved: false, quantity: 1)
        #expect(quantity.value?.spokenEnglish == "In cart, 1")
        let none = ProductCardLook.accessibility(offers: [], isSaved: false, quantity: 0)
        #expect(none.value == nil, "not in the cart")
    }

    @Test("The card's steps change the app's quantity and write which way, never the product")
    func drawnSteps() throws {
        let log = ComponentLog()
        let quantity = HeldValue(2)
        let drawn = DrawnAccessibility(Self.cartCard(quantity.binding).log(log.log))
        // The card's own element: the stepper VoiceOver skips offers a "Remove" of its own, which its tap runs.
        let isCard: (ViewAccessibility) -> Bool = { $0.value?.spokenEnglish?.hasPrefix("In cart") == true }
        try drawn.performAction(named: "Increase Quantity", where: isCard)
        #expect(quantity.value == 3)
        try drawn.performAction(named: "Decrease Quantity", where: isCard)
        #expect(quantity.value == 2, "a step reads the quantity the app holds as it runs")
        quantity.value = 1
        // Drawn again at one, where the minus becomes "Remove": the app's quantity changed outside the drawing.
        let one = DrawnAccessibility(Self.cartCard(quantity.binding).log(log.log))
        try one.performAction(named: "Remove", where: isCard)
        #expect(quantity.value == 0, "out of the cart")
        let own = log.sink.entries.filter { $0.category == ProductCardEvents.category && $0.level == .info }
        #expect(own.map(Written.init) == [
            Written(.info, "quantityChanged direction=up source=accessibility"),
            Written(.info, "quantityChanged direction=down source=accessibility"),
            Written(.info, "quantityChanged direction=down source=accessibility")
        ])
        #expect(!log.written.contains { $0.message.contains("sku-1") || $0.message.contains("Cotton") })
    }

    @Test("The plus shows while none is in the cart, and the stepper once there is, in place of \"In cart\"")
    func plusBecomesStepper() throws {
        let none = DrawnAccessibility(Self.cartCard(.constant(0)))
        #expect(throws: Never.self) { try none.activate(named: "Add to Cart") }
        #expect(!none.applied.contains(QuantityStepperLook.accessibility), "no stepper")
        let two = DrawnAccessibility(Self.cartCard(.constant(2)))
        #expect(throws: DrawnAccessibility.Missing.self) { try two.activate(named: "Add to Cart") }
        #expect(two.applied.contains(QuantityStepperLook.valueAccessibility(value: 2, canRemove: true)))
        let updating = AppliedAccessibilityReading.values(in: Self.cartCard(.constant(2), isUpdating: true))
        #expect(updating.contains(QuantityStepperLook.valueAccessibility(value: 2, canRemove: true, isUpdating: true)))
    }

    @Test("The stepper's own buttons write a person's change before the app's binding takes it")
    func stepperBinding() {
        let log = ComponentLog()
        let quantity = HeldValue(2)
        let stepped = ProductCardLook.cartQuantity(quantity.binding, events: ProductCardEvents(log: log.log))
        stepped.wrappedValue = 3
        stepped.wrappedValue = 2
        stepped.wrappedValue = 0
        stepped.wrappedValue = 0
        #expect(quantity.value == 0)
        #expect(log.written == [
            Written(.info, "quantityChanged direction=up source=control"),
            Written(.info, "quantityChanged direction=down source=control"),
            Written(.info, "quantityChanged direction=down source=control")
        ], "a set that changes nothing writes nothing")
    }

    /// A card that changed its height as its plus became a stepper moved every card under it in a grid.
    @Test("The card keeps its height as the plus becomes a stepper, in every theme", arguments: Theme.Family.allCases)
    func cartKeepsHeight(family: Theme.Family) throws {
        let plus = try ComponentDirection.draw(Self.cartCard(.constant(0)), in: family, direction: .leftToRight)
        let stepper = try ComponentDirection.draw(Self.cartCard(.constant(2)), in: family, direction: .leftToRight)
        #expect(plus.height == stepper.height, "\(family)")
        let sold = try ComponentDirection.draw(
            Self.cartCard(.constant(0), product: Self.soldOut),
            in: family,
            direction: .leftToRight
        )
        #expect(sold.height == plus.height, "\(family): sold out, the foot keeps its room")
    }

    @Test(
        "A card with the stepper shows inside a narrow phone in Hindi, Tamil and Telugu at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func cartScripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let product = ProductSummary(
            id: "s",
            title: Text(verbatim: sample.title),
            price: Pricing(amount: 499, currencyCode: "INR"),
            isSponsored: false
        )
        for style in ProductCardStyle.allCases {
            let card = ProductCard(
                product,
                cartQuantity: .constant(12),
                onAdd: {},
                onOpen: {},
                accessory: { Text(verbatim: sample.label) }
            )
            try ComponentScripts.expectInside(
                card.productCardStyle(style),
                textSize: textSize,
                width: Self.narrowPhoneWidth(of: style, at: textSize),
                "\(style)"
            )
        }
    }

    /// How wide a card is on a narrow phone in `style` at `textSize`, in points: a list's row as wide as the phone
    /// shows content; a tile 180 points, as two share the phone, but at accessibility sizes, where a grid lays out one
    /// column and a shelf shows one card whole with a share of the next, as wide as those make it.
    static func narrowPhoneWidth(of style: ProductCardStyle, at textSize: DynamicTypeSize) -> CGFloat {
        switch style {
        case .list:
            return ComponentScripts.narrowWidth
        case .grid:
            return textSize.isAccessibilitySize ? ComponentScripts.narrowWidth : 180
        case .compact:
            guard textSize.isAccessibilitySize else { return 180 }
            return ShelfLook.columns(
                in: ComponentScripts.narrowWidth,
                layout: ResolvedTheme(theme: .solid, settings: .standard).layout,
                sizeClass: .compact,
                stacksContent: true,
                tokens: ShelfTokens()
            ).cardWidth
        }
    }
}
