import SwiftUI

extension CartRow {
    /// Creates a read-only row for a line of a checkout's or an order's summary: what it is, how many and what it
    /// costs, with nothing to change.
    ///
    /// The row draws the line's words as the cart does, with "Quantity" and the app's `quantity` before the price,
    /// and no stepper, no checkbox, no chip and no buttons. VoiceOver reads it as its words, one element, such as
    /// "Cotton shirt, Indigo, M, Quantity, 2, ₹499"; what stops the line being ordered, where the app gives it, is
    /// read last.
    ///
    /// ```swift
    /// CartRow(summary: line, quantity: order.quantity(of: line))
    /// ```
    ///
    /// - Parameters:
    ///   - line: What the row shows.
    ///   - quantity: How many of it the order holds, shown as the app gives it.
    public init(summary line: CartLine, quantity: Int) {
        self.init(line: line, placement: .summary(quantity: quantity))
    }
}

/// What a cart row says of a line's quantity in a summary, and of what stops a line being ordered as it is.
extension CartRowLook {
    /// The symbol before what stops a line being ordered: a warning's, as a delivery that can't be made shows.
    static let issueSymbol = "exclamationmark.triangle.fill"

    /// What VoiceOver hears of a summary's quantity, as a part of the row's words: "Quantity", then `quantity` as
    /// its value, as the stepper says it in the cart.
    static func quantityAccessibility(_ quantity: Int) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(QuantityStepperLook.quantityWords)),
            value: .formatted(quantity, format: IntegerFormatStyle<Int>.number)
        )
    }

    /// Whether `line`'s issue shows: where the app gives one, in every form but among an order's lines, `isChoosing`,
    /// which say nothing about buying.
    static func showsIssue(_ line: CartLine, isChoosing: Bool) -> Bool {
        line.issue != nil && !isChoosing
    }
}

/// A summary's quantity: the kit's word "Quantity", then the number the app gives, in the secondary role, from the
/// leading edge. It only draws; VoiceOver reads it among the row's words.
struct CartRowQuantityLine: View {
    /// How many of the line the order holds.
    let quantity: Int

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            Text(QuantityStepperLook.quantityWords)
            Text(quantity, format: .number)
        }
        .textRole(.secondary)
        .viewAccessibility(CartRowLook.quantityAccessibility(quantity))
    }
}
