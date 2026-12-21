import SwiftUI

/// What a cart row says of how many of a line an order holds, where the app gives it to a line of an order.
extension CartRowLook {
    /// What VoiceOver hears of an order's quantity, as a part of the row's words: "Quantity", then `quantity` as its
    /// value, as the stepper says it in the cart.
    static func quantityAccessibility(_ quantity: Int) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(KitWords.quantity)),
            value: .formatted(quantity, format: IntegerFormatStyle<Int>.number)
        )
    }
}

/// An order's quantity: the kit's word "Quantity", then the number the app gives, in the secondary role, from the
/// leading edge. It only draws; VoiceOver reads it among the row's words.
struct CartRowQuantityLine: View {
    /// How many of the line the order holds.
    let quantity: Int

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            Text(KitWords.quantity)
            Text(quantity, format: .number)
        }
        .textRole(.secondary)
        .viewAccessibility(CartRowLook.quantityAccessibility(quantity))
    }
}
