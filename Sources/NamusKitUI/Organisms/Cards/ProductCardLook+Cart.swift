import SwiftUI

extension ProductCardLook {
    /// Where a product stands in the person's cart, on a card given the app's quantity: how many the cart holds, the
    /// quantities its stepper runs over, and whether the app is updating it.
    struct CartQuantity: Equatable {
        /// How many the cart holds; none or less for none.
        let quantity: Int
        /// The quantities the stepper runs over, from one; nil where the product can't be bought now, which shows no
        /// stepper.
        let range: ClosedRange<Int>?
        /// Whether the app is updating the quantity, such as checking the stock, so the stepper waits.
        let isUpdating: Bool

        /// Where `product` stands while the cart holds `quantity` of it, the app `isUpdating` it or not: the stepper
        /// runs over the range ``StockStatus`` gives for its stock and its most per order, as a cart's row does.
        init(_ quantity: Int, of product: ProductSummary, isUpdating: Bool) {
            self.init(
                quantity: quantity,
                range: product.stock.quantityRange(maximum: product.maximumQuantity, holding: quantity),
                isUpdating: isUpdating
            )
        }

        /// Where a product stands with `quantity` in the cart, the stepper running over `range`.
        init(quantity: Int, range: ClosedRange<Int>?, isUpdating: Bool) {
            self.quantity = quantity
            self.range = range
            self.isUpdating = isUpdating
        }

        /// Whether the stepper shows: while the cart holds some of a product that can be bought now.
        var showsStepper: Bool {
            quantity > 0 && range != nil
        }

        /// The steps the card offers, in order: one more below the range's top, then one fewer above its bottom, or,
        /// at its bottom, out of the cart; none while the stepper doesn't show or the app updates it, as the stepper
        /// waits.
        var steps: [Action] {
            guard let range, quantity > 0, !isUpdating else { return [] }
            var steps: [Action] = []
            if quantity < range.upperBound {
                steps.append(.increaseQuantity)
            }
            steps.append(quantity > range.lowerBound ? .decreaseQuantity : .removeFromCart)
            return steps
        }

        /// The quantity after `action`: one more, one fewer, or none, out of the cart; nil for a step it doesn't offer
        /// now, such as one more at the top or any while the app updates it.
        func quantity(after action: Action) -> Int? {
            guard steps.contains(action) else { return nil }
            return switch action {
            case .increaseQuantity: quantity + 1
            case .decreaseQuantity: quantity - 1
            default: 0
            }
        }
    }

    /// `quantity`, as the stepper on the card changes it: each change a person makes is written to `events`, up or
    /// down, from the card's control, before the app's binding takes it; a set to the quantity held writes nothing.
    static func cartQuantity(_ quantity: Binding<Int>, events: ProductCardEvents) -> Binding<Int> {
        Binding {
            quantity.wrappedValue
        } set: { newValue in
            let held = quantity.wrappedValue
            guard newValue != held else { return }
            events.quantityChanged(isUp: newValue > held, source: .control)
            quantity.wrappedValue = newValue
        }
    }

    /// Runs the cart's step `action`, chosen from `source`: sets the app's quantity, as `handlers` hold it, to what the
    /// step leaves, written to `events` first; nothing where the card has no quantity or doesn't offer the step now.
    /// A step VoiceOver asked for is announced through `handlers`' announcer, "In cart, 3" or "Removed from cart", as
    /// VoiceOver doesn't reliably read the card's value again after one of its actions; a person who tapped the
    /// stepper sees the number change. The stepper plays the theme's selection haptic as the quantity changes, so the
    /// step returns none.
    @MainActor
    static func step(
        _ action: Action,
        from source: Source,
        with handlers: Handlers,
        events: ProductCardEvents
    ) -> Theme.HapticEvent? {
        guard let binding = handlers.cartQuantity, let next = handlers.cart?.quantity(after: action) else {
            return nil
        }
        events.quantityChanged(isUp: action == .increaseQuantity, source: source)
        binding.wrappedValue = next
        if source == .accessibility, let announcer = handlers.announcer {
            var words = next > 0 ? inCartCount(next) : removedFromCart
            words.locale = handlers.locale
            announcer.announce(String(localized: words))
        }
        return nil
    }

    /// What VoiceOver hears as the card's value: "Saved" while the product `isSaved`, then "In cart" and how many while
    /// the cart holds some, `quantity`; nil for neither.
    static func value(isSaved: Bool?, quantity: Int?) -> ViewAccessibility.Words? {
        let held = quantity.flatMap { $0 > 0 ? inCartCount($0) : nil }
        switch (isSaved == true, held) {
        case (false, nil): return nil
        case (true, nil): return .kit(saved)
        case (false, let held?): return .kit(held)
        case (true, let held?): return SpokenList.joined([Text(saved), Text(held)]).map(ViewAccessibility.Words.given)
        }
    }

    /// "Removed from cart": what VoiceOver announces once its step took the last of a product out of the cart.
    static var removedFromCart: LocalizedStringResource {
        LocalizedStringResource(
            "Removed from cart",
            bundle: #bundle,
            comment: """
                VoiceOver's announcement on a product's card once the person's Remove action took the product out of \
                their shopping cart.
                """
        )
    }

    /// "In cart, 2": VoiceOver's value on a card while the cart holds some of the product, with how many, and what it
    /// announces after each of its steps.
    static func inCartCount(_ quantity: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "In cart, \(quantity)",
            bundle: #bundle,
            comment: """
                VoiceOver's value on a product's card while the person's shopping cart holds some of the product, with \
                how many, such as In cart, 2. The card shows the number between a minus and a plus button.
                """
        )
    }
}
