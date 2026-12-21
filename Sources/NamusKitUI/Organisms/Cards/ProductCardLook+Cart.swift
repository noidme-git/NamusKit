import SwiftUI

extension ProductCardLook {
    /// Where a product stands in the person's cart, on a card given the app's quantity: how many the cart holds, the
    /// quantities its stepper runs over, and whether the app is updating it.
    struct CartQuantity: Equatable {
        /// How many the cart holds; none or less for none.
        let quantity: Int
        /// The quantities the stepper runs over, from one.
        let range: ClosedRange<Int>
        /// Whether the app is updating the quantity, such as checking the stock, so the stepper waits.
        let isUpdating: Bool

        /// Where `product` stands while the cart holds `quantity` of it, the app `isUpdating` it or not: the stepper
        /// runs over ``ProductCardLook/quantityRange(stock:maximum:quantity:)`` for its stock and its most per order.
        init(_ quantity: Int, of product: ProductSummary, isUpdating: Bool) {
            self.init(
                quantity: quantity,
                range: ProductCardLook.quantityRange(
                    stock: product.stock,
                    maximum: product.maximumQuantity,
                    quantity: quantity
                ),
                isUpdating: isUpdating
            )
        }

        /// Where a product stands with `quantity` in the cart, the stepper running over `range`.
        init(quantity: Int, range: ClosedRange<Int>, isUpdating: Bool) {
            self.quantity = quantity
            self.range = range
            self.isUpdating = isUpdating
        }

        /// The steps the card offers, in order: one more below the range's top, then one fewer above its bottom, or,
        /// at its bottom, out of the cart; none while the cart holds none or the app updates it, as the stepper waits.
        var steps: [Action] {
            guard quantity > 0, !isUpdating else { return [] }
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

    /// The quantities a card's stepper runs over for a product with `stock`, of which one order may hold `maximum`,
    /// while the cart holds `quantity`: from one up to the most, fewer where the stock left is fewer, and up to the
    /// quantity held where that's more, as when the stock fell or the product can't be bought now, so the stepper
    /// shows what the cart holds, with its plus disabled, and only takes it down.
    static func quantityRange(stock: StockStatus, maximum: Int, quantity: Int) -> ClosedRange<Int> {
        var limit = stock.isAvailable ? maximum : 1
        if case .limited(let remaining) = stock.resolved {
            limit = min(limit, remaining)
        }
        return 1...max(limit, quantity, 1)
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
    /// The stepper plays the theme's selection haptic as the quantity changes, so the step returns none.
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

    /// "In cart, 2": VoiceOver's value on a card while the cart holds some of the product, with how many.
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
