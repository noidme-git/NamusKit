import SwiftUI

/// What one option of a product costs where that differs from the product's price, such as a larger storage: its own
/// price, and the price it sold at before where it's on sale.
///
/// A value the kit's pickers carry from ``VariantDimension/Option`` and ``SwatchPicker/Option`` to the
/// ``OptionPriceLine`` they draw.
struct OptionPrice: Equatable, Sendable {
    /// What the option costs.
    let price: Price
    /// The price it sold at before, where it's on sale; nil where it isn't.
    let originalPrice: Price?

    /// The discount to show, from ``originalPrice`` to ``price``, by ``Price/discountFraction(from:)``: nil under 1%,
    /// and without a price it sold at.
    var discountFraction: Decimal? {
        originalPrice.flatMap { price.discountFraction(from: $0) }
    }
}

/// One option's own price under its name, as a variant's chip or tile shows it: the amount, then a discount ``Badge``
/// where the option sold for more, "10% off".
///
/// The amount is struck through, with the option's name, where its picker strikes an option that can't be had; the
/// badge never is. The two sit on one line and wrap at the largest text sizes, from the `alignment` the picker gives,
/// so they mirror in right-to-left languages.
///
/// VoiceOver reads it as one element, the amount then the discount, "79,900 Indian rupees, 10 percent off", after the
/// option's name, which the picker's button or chip reads first. It only draws, and writes nothing to the log: an
/// amount is never logged.
///
/// - Made of: a ``PriceText`` and a discount ``Badge``, in a ``FlowStack``.
/// - Used by: ``VariantPicker``'s chips, through ``ChipGroup``, and ``SwatchPicker``'s tiles.
struct OptionPriceLine: View {
    private let price: OptionPrice
    private let alignment: HorizontalAlignment
    private let isStruck: Bool

    /// The line for `price`, its lines from `alignment`, the amount struck through where `isStruck`.
    init(_ price: OptionPrice, alignment: HorizontalAlignment = .leading, isStruck: Bool = false) {
        self.price = price
        self.alignment = alignment
        self.isStruck = isStruck
    }

    var body: some View {
        FlowStack(alignment: alignment, spacing: \.xSmall) {
            PriceText(price.price, zero: .amount)
                .strikethrough(isStruck)
            Badge(discount: price.discountFraction)
        }
        .viewAccessibility(OptionPriceLook.accessibility(price))
    }
}

/// What VoiceOver hears of an option's own price, as its line reads it and as a tile's button reads it after the
/// option's name.
enum OptionPriceLook {
    /// "79,900 Indian rupees, 10 percent off": the amount, then the discount a badge shows, where there is one.
    static func spoken(_ price: OptionPrice) -> Text {
        let amount = PriceFormat.spokenAmount(price.price)
        guard let percent = Badge.discountPercent(price.discountFraction) else { return amount }
        return SpokenList.joined([amount, Text(Badge.spokenDiscountWords(percent))]) ?? amount
    }

    /// The line read as one element, by ``spoken(_:)``.
    static func accessibility(_ price: OptionPrice) -> ViewAccessibility {
        ViewAccessibility(element: .ignoringParts, label: .words(.given(spoken(price))))
    }
}

#Preview("Option price line") {
    let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
    ThemesPreview {
        VStack(alignment: .leading) {
            OptionPriceLine(OptionPrice(price: rupees(79_900), originalPrice: rupees(88_900)))
            OptionPriceLine(OptionPrice(price: rupees(99_900), originalPrice: nil), isStruck: true)
        }
    }
}
