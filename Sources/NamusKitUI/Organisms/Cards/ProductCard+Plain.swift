import SwiftUI

extension ProductCard where Accessory == EmptyView {
    /// Creates a product's card.
    ///
    /// - Parameters:
    ///   - product: What the card shows.
    ///   - isSaved: Whether the person saved the product, which the heart changes; nil, the default, shows no heart.
    ///   - isInCart: Whether the product is in the cart: "In cart" shows in place of the plus button. False by default;
    ///     where the app gives `cartQuantity`, the quantity says it.
    ///   - cartQuantity: How many of the product the cart holds: above none, a ``QuantityStepper`` beside the card's
    ///     button, under its words, shows it in place of the plus button and "In cart", and changes it; its minus at
    ///     one sets none, taking it out of the cart. Nil, the default, for a card that shows "In cart" instead.
    ///   - isUpdatingCart: Whether the app is updating the cart's quantity, such as checking the stock: the plus button
    ///     and the stepper wait. False by default.
    ///   - onAdd: What the plus button does: put the product in the cart. Nil, the default, shows no plus button.
    ///   - onExplainSponsored: What asking why a sponsored product shows does, from the card's menu and VoiceOver's
    ///     actions; nil, the default, offers no explanation.
    ///   - menuItems: The app's own items, after the card's own in its menu and VoiceOver's actions, in the order
    ///     given; none by default.
    ///   - onOpen: What a tap on the card does: open the product.
    public init(
        _ product: ProductSummary,
        isSaved: Binding<Bool>? = nil,
        isInCart: Bool = false,
        cartQuantity: Binding<Int>? = nil,
        isUpdatingCart: Bool = false,
        onAdd: (() -> Void)? = nil,
        onExplainSponsored: (() -> Void)? = nil,
        menuItems: [MenuAction] = [],
        onOpen: @escaping () -> Void
    ) {
        self.init(
            product,
            isSaved: isSaved,
            isInCart: isInCart,
            cartQuantity: cartQuantity,
            isUpdatingCart: isUpdatingCart,
            onAdd: onAdd,
            onExplainSponsored: onExplainSponsored,
            menuItems: menuItems,
            onOpen: onOpen,
            accessory: { EmptyView() }
        )
    }
}
