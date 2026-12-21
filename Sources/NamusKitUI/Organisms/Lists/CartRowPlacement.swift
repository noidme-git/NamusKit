import SwiftUI

/// Where a cart row's line is: in the cart, with its quantity, saved for later, or among an order's lines, read-only.
enum CartRowPlacement {
    /// In the cart, with what the app gives there.
    case cart(CartRowInCart)
    /// Saved for later: what moving it to the cart does, and what removing it does.
    case saved(onMoveToCart: () -> Void, onRemove: () -> Void)
    /// Among an order's lines, such as a checkout's summary or an order's details: what was bought, with how many of
    /// it where the app gives that, and nothing to act on.
    case ordered(quantity: Int?)

    /// Whether the line is saved for later.
    var isSaved: Bool {
        if case .saved = self { true } else { false }
    }

    /// Whether the line is among an order's lines, which shows nothing about buying it.
    var isOrdered: Bool {
        if case .ordered = self { true } else { false }
    }

    /// Whether the line is chosen in the cart; nil where it can't be chosen there, or isn't in the cart.
    var isSelected: Binding<Bool>? {
        if case .cart(let cart) = self { cart.isSelected } else { nil }
    }

    /// What a tap on the line's options does; nil where the app doesn't let people change them, or the line isn't in
    /// the cart.
    var onChangeVariant: (() -> Void)? {
        if case .cart(let cart) = self { cart.onChangeVariant } else { nil }
    }

    /// What removing one of the line's extras does; nil where the app doesn't remove them, or the line isn't in the
    /// cart.
    var onRemoveAddOn: (@MainActor (CartLine.AddOn.ID) async -> Void)? {
        if case .cart(let cart) = self { cart.onRemoveAddOn } else { nil }
    }

    /// What saving the line for later does; nil where the app offers none, or the line is saved already.
    var onSaveForLater: (() -> Void)? {
        if case .cart(let cart) = self { cart.onSaveForLater } else { nil }
    }

    /// What moving the line to the cart does; nil for a line in the cart.
    var onMoveToCart: (() -> Void)? {
        if case .saved(let onMoveToCart, _) = self { onMoveToCart } else { nil }
    }

    /// What removing the line does; nil for a line of an order, which offers no removing.
    var onRemove: (() -> Void)? {
        switch self {
        case .cart(let cart): cart.onRemove
        case .saved(_, let onRemove): onRemove
        case .ordered: nil
        }
    }
}

/// What the app gives a cart row in the cart: how many, whether it's updating that, whether the line is chosen where
/// people can choose it, what changing its options, saving it for later and removing it do, its own actions, and what
/// removing one of its extras does.
struct CartRowInCart {
    /// How many the person buys, which the stepper sets.
    let quantity: Binding<Int>
    /// Whether the app is updating the quantity: the stepper waits.
    let isUpdating: Bool
    /// Whether the line is chosen, which its checkbox changes; nil where it can't be chosen, with no checkbox.
    let isSelected: Binding<Bool>?
    /// What a tap on the line's options does; nil where the app doesn't let people change them here.
    let onChangeVariant: (() -> Void)?
    /// What saving the line for later does; nil where the app offers none.
    let onSaveForLater: (() -> Void)?
    /// The app's own actions on the line, in order; none where it gives none.
    let actions: [MenuAction]
    /// What removing one of the line's extras does, awaited; nil where the app doesn't remove them here.
    let onRemoveAddOn: (@MainActor (CartLine.AddOn.ID) async -> Void)?
    /// What removing the line does.
    let onRemove: () -> Void
}
