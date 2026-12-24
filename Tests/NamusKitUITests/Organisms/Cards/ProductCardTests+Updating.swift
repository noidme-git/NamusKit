import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A product card while the app updates the cart, after VoiceOver's steps, and for a product the cart holds that can't
/// be bought now: the plus that waits in place, what VoiceOver hears, and the quantities the card offers.
extension ProductCardTests {
    /// The times the card's add ran.
    final class Adds {
        var count = 0
    }

    /// A card that drops its plus while the app updates the cart moved every card under it in a grid, and left the
    /// person nothing to show their tap was taken.
    @Test(
        "While the app updates the cart, the plus stays in place and waits, and the card keeps its size",
        arguments: [ProductCardStyle.grid, .list]
    )
    func plusWaitsWhileUpdating(style: ProductCardStyle) throws {
        let adds = Adds()
        func card(isUpdating: Bool) -> some View {
            ProductCard(Self.shirt, isUpdatingCart: isUpdating, onAdd: { adds.count += 1 }, onOpen: {})
                .productCardStyle(style)
                .frame(width: style == .list ? 340 : 180)
        }
        let idle = try ComponentDirection.draw(card(isUpdating: false), in: .solid, direction: .leftToRight)
        let updating = try ComponentDirection.draw(card(isUpdating: true), in: .solid, direction: .leftToRight)
        #expect(updating.width == idle.width && updating.height == idle.height, "\(style)")
        try DrawnAccessibility(card(isUpdating: true)).activate(named: "Add to cart")
        #expect(adds.count == 0, "the plus is drawn, and waits: \(style)")
        try DrawnAccessibility(card(isUpdating: false)).activate(named: "Add to cart")
        #expect(adds.count == 1, "\(style)")
        let waiting = DrawnAccessibility(card(isUpdating: true))
        #expect(throws: DrawnAccessibility.Missing.self, "the card offers no Add while it waits") {
            try waiting.performAction(named: "Add to cart")
        }
    }

    /// The plus waited dimmed and silent: VoiceOver heard neither that the card took the add nor that it's working.
    @Test("While the app updates the cart, the plus reads \"In progress\", announced once as it starts")
    func plusInProgress() {
        let heard = HeardAnnouncements()
        func card(isUpdating: Bool) -> some View {
            ProductCard(Self.shirt, isUpdatingCart: isUpdating, onAdd: {}, onOpen: {})
                .frame(width: 180)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
        }
        let inProgress = ButtonLoadingLook.accessibility(isLoading: true)
        #expect(AppliedAccessibilityReading.values(in: card(isUpdating: true)).contains(inProgress))
        #expect(!AppliedAccessibilityReading.values(in: card(isUpdating: false)).contains(inProgress))
        let stage = Stage(card(isUpdating: false))
        stage.show(card(isUpdating: true))
        stage.show(card(isUpdating: true))
        stage.show(card(isUpdating: false))
        #expect(heard.words == ["In progress"], "once, as the wait starts; not while it lasts, nor as it ends")
    }

    /// VoiceOver doesn't reliably read an element's value again after one of its actions, so a step left the person
    /// hearing nothing of how many the cart holds now.
    @Test("Each of VoiceOver's steps is announced with how many the cart holds, or that it's out; a tap, nothing")
    func stepsAnnounced() throws {
        let heard = HeardAnnouncements()
        let quantity = HeldValue(2)
        let isCard: (ViewAccessibility) -> Bool = { $0.value?.spokenEnglish?.hasPrefix("In cart") == true }
        func drawn() -> DrawnAccessibility {
            DrawnAccessibility(
                Self.cartCard(quantity.binding)
                    .environment(\.announcer, Announcer { heard.announce($0) })
                    .environment(\.locale, Locale(identifier: "en"))
            )
        }
        try drawn().performAction(named: "Increase quantity", where: isCard)
        try drawn().performAction(named: "Decrease quantity", where: isCard)
        quantity.value = 1
        try drawn().performAction(named: "Remove", where: isCard)
        #expect(heard.words == ["In cart, 3", "In cart, 2", "Removed from cart"])
        quantity.value = 2
        // The stepper's own plus, as a tap on it runs: the person sees the number change, so nothing is announced.
        try drawn().activate(named: "Increase quantity")
        #expect(quantity.value == 3)
        #expect(heard.words.count == 3, "a tap on the stepper is heard as the stepper reads it")
    }

    /// The card's stepper stepped a sold-out product the cart held, while the cart's own row showed no stepper for it.
    @Test("A product the cart holds that can't be bought now shows \"In cart\", with no stepper and no steps")
    func soldOutInCart() throws {
        let drawn = DrawnAccessibility(Self.cartCard(.constant(2), product: Self.soldOut))
        #expect(!drawn.applied.contains(QuantityStepperLook.valueAccessibility(value: 2, canRemove: true)))
        #expect(throws: DrawnAccessibility.Missing.self) { try drawn.performAction(named: "Decrease quantity") }
    }
}
