import SwiftUI

/// A price as a listing shows it: the amount to pay, the original price struck through, the discount between them,
/// the unit price, a second price for some buyers, and a caption under it, such as "Incl. of all taxes"; or how
/// something is priced, a range of prices until a choice such as a size settles the one to pay, or a price per period,
/// such as a rent's.
///
/// The discount is worked out from the two prices by ``Price/discountFraction(from:)``, rounded down to a whole
/// percent and left out under 1%, so the label never promises more than the saving; with no original price, or one no
/// higher than the price, it shows the price alone. The wording of the caption, the original price's caption (such as
/// "MRP"), the second price's words (such as "for members") and the unit are the app's, as the rules of its market
/// ask. An amount of zero reads "Free", unless the app asks for the amount. A price that can't be bought now, such as
/// one out of stock, is drawn in the disabled colour with "Unavailable" written under it, and read with "Unavailable"
/// after it, so the state shows by words as well as colour, to everyone.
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
/// PriceLabel(product.pricing)                                             // ₹499 – ₹899, before a size is chosen
/// PriceLabel(Pricing(amount: 15_000, currencyCode: "INR", period: .month)) // ₹15,000/month
/// PriceLabel(
///     offer.price,
///     original: offer.mrp,
///     secondPrice: PriceLabel.SecondPrice(memberPrice, caption: Text("for members"))
/// )
/// .priceTone(.deal)
/// ```
///
/// A ``Pricing`` shows as ``PriceText`` shows one: a range with its two ends and a dash between them, "₹499 – ₹899",
/// the lower first whichever order they came in, and a period after the amount or the range, "₹15,000/month", each as
/// an amount, never "Free"; ends of the same amount are one price, and two currencies never make a range. One price
/// paid once shows as a price does. In the deal tone (``SwiftUI/View/priceTone(_:)``) the amount to pay takes the
/// theme's accent, only where an original price higher than it is struck through beside it; anywhere else the label
/// looks as it always has.
///
/// Its parts sit side by side, the price first, and wrap onto more lines at the accessibility text sizes, as
/// ``PriceText`` and ``OriginalPriceText`` stack their own. A second price takes a line of its own under them, its
/// amount then its words. It keeps room around its words for the marks Devanagari, Tamil and Telugu draw past their
/// lines, so a caption's marks stay inside it. VoiceOver reads it as one element, in the order it shows: "499 Indian
/// rupees, Original price 999 Indian rupees, 50 percent off, 449 Indian rupees, for members, Incl. of all taxes"; a
/// range as "From 499 Indian rupees to 899 Indian rupees", and a period after it, "a month". It looks the way
/// ``PriceLabelTokens`` and the theme say:
/// the space between its parts, the discount's and the deal's tones and the caption's role.
///
/// It only draws, and writes nothing to the log: an amount is never logged, and the app writes the change that sets
/// it.
///
/// Don't use it to work out a price, such as a total or a discount you decided yourself: give it the amounts the app
/// worked out. Strike only a price the product really sold at.
///
/// - Made of: a ``PriceText``, an ``OriginalPriceText``, a discount ``Badge`` and a caption in its text role, on one
///   line where they fit and wrapped as a ``FlowStack`` wraps where they don't, a second ``PriceText`` with its
///   words, inside a ``TextMarkRoom``.
/// - Used by: ``CartRow``, ``ListingRow``, ``ProductCard``, and an app's rows and pages, and the price in an action
///   bar's summary,
///   and ``DealCard``'s price.
public struct PriceLabel: View {
    /// A price for some buyers or one way to pay, shown on a line under the price everyone pays, with the app's words
    /// after it: "₹449 for members", "₹479 with the app".
    public struct SecondPrice: Sendable, Equatable {
        /// The price.
        public var price: Price
        /// Who or what it's for, in the app's words, read after the amount: "for members".
        public var caption: Text

        /// Creates a second price.
        ///
        /// - Parameters:
        ///   - price: The price.
        ///   - caption: Who or what it's for, in the app's words, shown after the amount.
        public init(_ price: Price, caption: Text) {
            self.price = price
            self.caption = caption
        }
    }

    private let pricing: Pricing
    private let original: Price?
    private let originalCaption: Text?
    private let secondPrice: SecondPrice?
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
    ///   - secondPrice: A price for some buyers or one way to pay, with the app's words, on a line of its own; none by
    ///     default.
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
        secondPrice: SecondPrice? = nil,
        caption: Text? = nil,
        unitPrice: PriceText.UnitPrice? = nil,
        emphasis: PriceText.Emphasis = .regular,
        zero: PriceText.Zero = .free,
        isAvailable: Bool = true
    ) {
        self.pricing = Pricing(price)
        self.original = original
        self.originalCaption = originalCaption
        self.secondPrice = secondPrice
        self.caption = caption
        self.unitPrice = unitPrice
        self.emphasis = emphasis
        self.zero = zero
        self.isAvailable = isAvailable
    }

    /// Creates a price label for how something is priced: one price, or a range, such as a product's across its sizes
    /// before one is chosen, paid once or per period, such as a rent.
    ///
    /// A range or a price per period has no original price, second price or unit price: those belong to the one price
    /// paid once that a choice settles. One price paid once shows as the label of that price shows it, and an amount of
    /// zero reads "Free".
    ///
    /// - Parameters:
    ///   - pricing: How it's priced; its ends are already in order, and in one currency.
    ///   - caption: Words under the prices, such as "Incl. of all taxes", in the app's words.
    ///   - emphasis: How much the prices stand out: regular in a list, prominent on a product's page.
    ///   - isAvailable: Whether it can be bought now; as for a single price.
    public init(
        _ pricing: Pricing,
        caption: Text? = nil,
        emphasis: PriceText.Emphasis = .regular,
        isAvailable: Bool = true
    ) {
        self.init(pricing, original: nil, caption: caption, emphasis: emphasis, isAvailable: isAvailable)
    }

    /// Creates a price label for how a product is priced, with the price it sold at before: struck through beside
    /// one price paid once, where it's higher, and left out beside a range or a price per period, which have no one
    /// price to compare. As the kit's product cards show a ``ProductSummary``'s price.
    init(
        _ pricing: Pricing,
        original: Price?,
        caption: Text? = nil,
        emphasis: PriceText.Emphasis = .regular,
        isAvailable: Bool = true
    ) {
        self.pricing = pricing
        self.original = original
        self.originalCaption = nil
        self.secondPrice = nil
        self.caption = caption
        self.unitPrice = nil
        self.emphasis = emphasis
        self.zero = .free
        self.isAvailable = isAvailable
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.priceTone) private var tone

    /// The price label.
    public var body: some View {
        let tokens = theme.components.priceLabel
        let metrics = PriceLabelMetrics(tokens, in: theme)
        let look = PriceLabelLook(pricing: pricing, original: original)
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
                if let secondPrice, pricing.single != nil {
                    secondLine(secondPrice, metrics: metrics)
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
                Text(KitWords.unavailable)
                    .textRole(metrics.captionRole)
                    .fixedSize(horizontal: false, vertical: true)
                    .viewAccessibility(.hidden)
            }
        }
        .textMarkRoom()
        .viewAccessibility(Self.accessibility(isAvailable: isAvailable))
    }

    /// The price, the original price where it's higher, and the discount between them; or a range, or a price per
    /// period, as ``PriceText`` shows one.
    @ViewBuilder
    private func parts(_ look: PriceLabelLook, metrics: PriceLabelMetrics) -> some View {
        if let price = pricing.single {
            PriceText(
                price,
                emphasis: emphasis,
                unitPrice: unitPrice,
                zero: zero,
                amountTone: look.amountTone(tone, dealTone: metrics.dealTone)
            )
            if let shownOriginal = look.shownOriginal {
                OriginalPriceText(shownOriginal, caption: originalCaption)
            }
            if look.discount != nil {
                Badge(discount: look.discount, tone: metrics.discountTone)
            }
        } else {
            PriceText(pricing, emphasis: emphasis)
        }
    }

    /// The second price's line: its amount, then the app's words for it, side by side, and stacked at the
    /// accessibility text sizes.
    private func secondLine(_ second: SecondPrice, metrics: PriceLabelMetrics) -> some View {
        let line = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: metrics.spacing,
            stackedSpacing: theme.spacing.xxSmall
        )
        return line {
            PriceText(second.price, zero: zero)
            second.caption
                .textRole(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What VoiceOver hears of a price label: one element, its parts in order (the price, the range or the price per
    /// period, the original
    /// price, the discount, the second price and the caption), with "Unavailable" as its value when it can't be bought.
    static func accessibility(isAvailable: Bool) -> ViewAccessibility {
        ViewAccessibility(element: .combined, value: isAvailable ? nil : .kit(KitWords.unavailable))
    }
}

/// What a price label shows of how it's priced beside the price it sold at before: the original price only beside one
/// price paid once, and only where it's higher, the discount the kit's one rule gives between them, and the amount's
/// tone where it's a deal.
struct PriceLabelLook: Equatable {
    /// The original price, struck through; nil where there's none, it isn't higher than the price, or there's no one
    /// price paid once to compare it with.
    let shownOriginal: Price?
    /// The discount the badge shows, as a fraction; nil where there's none to show.
    let discount: Decimal?

    /// The look of `pricing` beside `original`.
    init(pricing: Pricing, original: Price?) {
        // A range or a price per period has no one price a discount is measured to.
        guard let price = pricing.single, let original else {
            shownOriginal = nil
            discount = nil
            return
        }
        discount = price.discountFraction(from: original)
        // Strike only a price that's higher, as both show, in the same currency: what a discount is measured from.
        shownOriginal = original.isHigher(than: price) ? original : nil
    }

    /// The tone the amount to pay is drawn in where the labels are in `tone`: `dealTone` for a deal beside a higher
    /// price it sold at, which the label strikes through; nil, the role's own colour, otherwise.
    func amountTone(_ tone: PriceTone, dealTone: Tone) -> Tone? {
        tone == .deal && shownOriginal != nil ? dealTone : nil
    }
}

/// A price label's spacing, tones and caption role where it's drawn: its tokens over the theme's.
struct PriceLabelMetrics: Hashable {
    /// The space between its parts on a line.
    let spacing: CGFloat
    /// The tone of the discount badge.
    let discountTone: Tone
    /// The role of the caption.
    let captionRole: TextRole
    /// The tone of a deal's amount.
    let dealTone: Tone

    /// The metrics of a price label with `tokens` in `theme`.
    init(_ tokens: PriceLabelTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
        discountTone = tokens.discountTone ?? .success
        captionRole = tokens.captionRole ?? .caption
        dealTone = tokens.dealTone ?? .accent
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
            PriceLabel(Pricing(amount: 15_000, currencyCode: "INR", period: .month))
            PriceLabel(
                Price(amount: 499, currencyCode: "INR"),
                original: Price(amount: 999, currencyCode: "INR"),
                secondPrice: PriceLabel.SecondPrice(
                    Price(amount: 449, currencyCode: "INR"),
                    caption: Text(verbatim: "for members")
                )
            )
            .priceTone(.deal)
        }
    }
}
