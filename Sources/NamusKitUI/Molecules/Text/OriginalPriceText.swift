import SwiftUI

/// The price before a discount, or the list price or MRP, struck through in the quieter text colour, after an
/// optional caption such as "MRP".
///
/// Show it beside the ``PriceText`` people pay. The strike says "was" to the eye; VoiceOver can't see it, so it
/// reads "Original price" and the amount with its currency's name, after the caption. The amount is formatted as
/// ``PriceText`` formats one. At the accessibility text sizes the caption sits above the amount. The view only draws,
/// and writes nothing to the log.
///
/// ```swift
/// HStack(alignment: .firstTextBaseline) {
///     PriceText(product.price)
///     OriginalPriceText(product.mrp, caption: Text("MRP"))
/// }
/// ```
///
/// Don't use it for a price people pay: that's ``PriceText``. Strike only a price the product really sold at.
///
/// - Made of: the caption and the struck amount, in the secondary text role, formatted as ``PriceText`` formats one.
/// - Used by: ``PriceLabel``, and an app's product prices.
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
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.xSmall,
            stackedSpacing: theme.spacing.xxSmall
        )
        layout {
            if let caption {
                caption
            }
            Text(PriceFormat.shownAmount(of: price), format: PriceFormat.shownStyle(for: price))
                .strikethrough()
                .monospacedDigit()
                .viewAccessibility(Self.amountAccessibility(price))
        }
        .textRole(.secondary)
        .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of an original price: one element, the caption, if there is one, then the struck amount.
    static let accessibility = ViewAccessibility(element: .combined)

    /// What VoiceOver hears of the struck amount: "Original price", then the amount in words.
    static func amountAccessibility(_ price: Price) -> ViewAccessibility {
        ViewAccessibility(label: .words(spoken(price)))
    }

    /// "Original price 999 Indian rupees": the struck price as VoiceOver reads it.
    static func spoken(_ price: Price) -> ViewAccessibility.Words {
        .kit(LocalizedStringResource(
            "Original price \(PriceFormat.shownAmount(of: price), format: PriceFormat.spokenStyle(for: price))",
            bundle: #bundle,
            comment: "VoiceOver's reading of a struck-through price before a discount: Original price 999 rupees."
        ))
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
