import SwiftUI

/// A price as a listing shows it: the amount to pay, the original price struck through, the discount between them,
/// the unit price, and a caption under it, such as "Incl. of all taxes".
///
/// The discount is worked out from the two prices by ``Price/discountFraction(from:)``, rounded down to a whole
/// percent and left out under 1%, so the label never promises more than the saving; with no original price, or one no
/// higher than the price, it shows the price alone. The wording of the caption, the original price's caption (such as
/// "MRP") and the unit are the app's, as the rules of its market ask. An amount of zero reads "Free", unless the app
/// asks for the amount. A price that can't be bought now, such as one out of stock, is drawn in the disabled colour
/// with "Unavailable" written under it, and read with "Unavailable" after it, so the state shows by words as well as
/// colour, to everyone.
///
/// ```swift
/// PriceLabel(
///     product.price,
///     original: product.mrp,
///     originalCaption: Text("MRP"),
///     caption: Text("Incl. of all taxes"),
///     emphasis: .prominent
/// )
/// PriceLabel(pack.price, unitPrice: PriceText.UnitPrice(pack.per100Grams, per: Text("100 g")))
/// PriceLabel(product.price, isAvailable: false)
/// ```
///
/// Its parts sit side by side, the price first, and wrap onto more lines at the accessibility text sizes, as
/// ``PriceText`` and ``OriginalPriceText`` stack their own. It keeps room around its words for the marks Devanagari,
/// Tamil and Telugu draw past their lines, so a caption's marks stay inside it. VoiceOver reads it as one element:
/// "499 Indian rupees, Original price 999 Indian rupees, 50 percent off, Incl. of all taxes". It looks the way
/// ``PriceLabelTokens`` and the theme say: the space between its parts, the discount's tone and the caption's role.
///
/// It only draws, and writes nothing to the log: an amount is never logged, and the app writes the change that sets
/// it.
///
/// Don't use it to work out a price, such as a total or a discount you decided yourself: give it the amounts the app
/// worked out. Strike only a price the product really sold at.
///
/// - Made of: a ``PriceText``, an ``OriginalPriceText``, a discount ``Badge`` and a caption in its text role, on one
///   line where they fit and wrapped as a ``FlowStack`` wraps where they don't, inside a ``TextMarkRoom``.
/// - Used by: an app's product cards, rows and pages, and the price in an action bar's summary.
public struct PriceLabel: View {
    private let price: Price
    private let original: Price?
    private let originalCaption: Text?
    private let caption: Text?
    private let unitPrice: PriceText.UnitPrice?
    private let emphasis: PriceText.Emphasis
    private let zero: PriceText.Zero
    private let isAvailable: Bool

    /// Creates a price label.
    ///
    /// - Parameters:
    ///   - price: What to pay.
    ///   - original: The price before the discount, such as the list price or MRP; none by default. It shows, struck
    ///     through, only when it's higher than `price`.
    ///   - originalCaption: Words before the original price, such as "MRP", in the app's words.
    ///   - caption: Words under the price, such as "Incl. of all taxes", in the app's words.
    ///   - unitPrice: The price of one unit, shown after the price.
    ///   - emphasis: How much the price stands out: regular in a list, prominent on a product's page.
    ///   - zero: What an amount of zero reads: "Free" by default, or the amount.
    ///   - isAvailable: Whether it can be bought now; an unavailable price is drawn in the disabled colour, with
    ///     "Unavailable" written under it and read after it.
    public init(
        _ price: Price,
        original: Price? = nil,
        originalCaption: Text? = nil,
        caption: Text? = nil,
        unitPrice: PriceText.UnitPrice? = nil,
        emphasis: PriceText.Emphasis = .regular,
        zero: PriceText.Zero = .free,
        isAvailable: Bool = true
    ) {
        self.price = price
        self.original = original
        self.originalCaption = originalCaption
        self.caption = caption
        self.unitPrice = unitPrice
        self.emphasis = emphasis
        self.zero = zero
        self.isAvailable = isAvailable
    }

    @Environment(\.resolvedTheme) private var theme

    /// The price label.
    public var body: some View {
        let tokens = theme.components.priceLabel
        let metrics = PriceLabelMetrics(tokens, in: theme)
        let look = PriceLabelLook(price: price, original: original)
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                // On one line, on the prices' baseline, where it fits; else wrapped, the price first.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: metrics.spacing) {
                        parts(look, metrics: metrics)
                    }
                    FlowLayout(alignment: .leading, spacing: metrics.spacing, lineSpacing: theme.spacing.xxSmall) {
                        parts(look, metrics: metrics)
                    }
                }
                if let caption {
                    caption
                        .textRole(metrics.captionRole)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .opacity(isAvailable ? 1 : theme.opacities.disabled)
            if !isAvailable {
                // Written at full strength, so it reads; VoiceOver hears it once, as the label's value.
                Text(Self.unavailableWords)
                    .textRole(metrics.captionRole)
                    .fixedSize(horizontal: false, vertical: true)
                    .viewAccessibility(.hidden)
            }
        }
        .textMarkRoom()
        .viewAccessibility(Self.accessibility(isAvailable: isAvailable))
    }

    /// The price, the original price where it's higher, and the discount between them.
    @ViewBuilder
    private func parts(_ look: PriceLabelLook, metrics: PriceLabelMetrics) -> some View {
        PriceText(price, emphasis: emphasis, unitPrice: unitPrice, zero: zero)
        if let shownOriginal = look.shownOriginal {
            OriginalPriceText(shownOriginal, caption: originalCaption)
        }
        if look.discount != nil {
            Badge(discount: look.discount, tone: metrics.discountTone)
        }
    }

    /// What VoiceOver hears of a price label: one element, its parts in order (the price, the original price, the
    /// discount and the caption), with "Unavailable" as its value when it can't be bought.
    static func accessibility(isAvailable: Bool) -> ViewAccessibility {
        ViewAccessibility(element: .combined, value: isAvailable ? nil : unavailable)
    }

    /// "Unavailable": what VoiceOver adds to a price that can't be bought now.
    static var unavailable: ViewAccessibility.Words {
        .kit(unavailableWords)
    }

    /// "Unavailable": written under a price that can't be bought now, and read by VoiceOver after it.
    static var unavailableWords: LocalizedStringResource {
        LocalizedStringResource(
            "Unavailable",
            bundle: #bundle,
            comment: "Under a price that can't be bought now, as one out of stock; VoiceOver reads it after the price."
        )
    }
}

/// What a price label shows of its two prices: the original price only where it's higher, and the discount the
/// kit's one rule gives between them.
struct PriceLabelLook: Equatable {
    /// The original price, struck through; nil where there's none, or it isn't higher than the price.
    let shownOriginal: Price?
    /// The discount the badge shows, as a fraction; nil where there's none to show.
    let discount: Decimal?

    /// The look of `price` beside `original`.
    init(price: Price, original: Price?) {
        let discount = original.flatMap(price.discountFraction(from:))
        self.discount = discount
        // Strike only a price that's higher, in the same currency: what a discount is measured from.
        if let original, original.currencyCode == price.currencyCode, original.amount > price.amount {
            shownOriginal = original
        } else {
            shownOriginal = nil
        }
    }
}

/// A price label's spacing, discount tone and caption role where it's drawn: its tokens over the theme's.
struct PriceLabelMetrics: Hashable {
    /// The space between its parts on a line.
    let spacing: CGFloat
    /// The tone of the discount badge.
    let discountTone: Tone
    /// The role of the caption.
    let captionRole: TextRole

    /// The metrics of a price label with `tokens` in `theme`.
    init(_ tokens: PriceLabelTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
        discountTone = tokens.discountTone ?? .success
        captionRole = tokens.captionRole ?? .caption
    }
}

#Preview("Price label") {
    ThemesPreview {
        VStack(alignment: .leading, spacing: 12) {
            PriceLabel(Price(amount: 499, currencyCode: "INR"))
            PriceLabel(
                Price(amount: 499, currencyCode: "INR"),
                original: Price(amount: 999, currencyCode: "INR"),
                originalCaption: Text(verbatim: "MRP"),
                caption: Text(verbatim: "Incl. of all taxes"),
                emphasis: .prominent
            )
            PriceLabel(Price(amount: 0, currencyCode: "INR"))
            PriceLabel(Price(amount: 1_299, currencyCode: "INR"), isAvailable: false)
        }
    }
}
