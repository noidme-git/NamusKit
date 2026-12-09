import SwiftUI

/// The price before a discount, or the list price or MRP, struck through in the quieter text colour, after an
/// optional caption such as "MRP".
///
/// Show it beside the ``PriceText`` people pay. The strike says "was" to the eye; VoiceOver can't see it, so it
/// reads "Original price" and the amount with its currency's name, after the caption. The amount is formatted as
/// ``PriceText`` formats one. The view only draws, and writes nothing to the log.
///
/// ```swift
/// HStack(alignment: .firstTextBaseline) {
///     PriceText(product.price)
///     OriginalPriceText(product.mrp, caption: Text("MRP"))
/// }
/// ```
public struct OriginalPriceText: View {
    private let price: Price
    private let caption: Text?

    /// Creates the text of an original price.
    ///
    /// - Parameters:
    ///   - price: The price before the discount, or the list price or MRP.
    ///   - caption: Words before the price, such as "MRP", in the app's words; none by default.
    public init(_ price: Price, caption: Text? = nil) {
        self.price = price
        self.caption = caption
    }

    @Environment(\.resolvedTheme) private var theme

    /// The original price.
    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            if let caption {
                caption
            }
            Text(PriceFormat.shownAmount(of: price), format: PriceFormat.shownStyle(for: price))
                .strikethrough()
                .monospacedDigit()
                .accessibilityLabel(Self.spoken(price))
        }
        .textRole(.secondary)
        .accessibilityElement(children: .combine)
    }

    /// "Original price 999 Indian rupees": the struck price as VoiceOver reads it.
    static func spoken(_ price: Price) -> Text {
        Text(
            "Original price \(PriceFormat.shownAmount(of: price), format: PriceFormat.spokenStyle(for: price))",
            bundle: #bundle,
            comment: "VoiceOver's reading of a struck-through price before a discount: Original price 999 rupees."
        )
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            OriginalPriceText(Price(amount: 999, currencyCode: "INR"))
            OriginalPriceText(Price(amount: 1_999, currencyCode: "INR"), caption: Text(verbatim: "MRP"))
        }
    }
}
