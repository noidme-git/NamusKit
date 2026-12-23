import SwiftUI

/// The amount to pay, in the person's locale, with the unit price after it when there's one: "₹1,00,000",
/// "₹249 ₹99/100 g"; or how something is priced, a range or a price per period: "₹500 – ₹800", "₹15,000/month". An
/// amount of zero reads "Free", unless the app asks for the amount; an end of a range, or an amount paid each period,
/// reads as the amount.
///
/// The amount is formatted, never worked out: the view shows the ``Price`` it's given, grouped and with the currency
/// symbol of the environment's locale, so ₹100000 reads "₹1,00,000" in India. A whole amount shows no minor units
/// (₹499, $5); any other shows the currency's minor units (₹499.50) and every further digit it has (₹0.995, as a
/// unit price can be), so a price written exactly is never rounded. An amount that came through a `Double` shows the
/// digits it was written with: `Decimal(19.99)` is 19.98999999999999488, and shows as $19.99. A range shows its two
/// ends, lowest first, with the dash a range takes between them, and a period follows the amount or the range.
/// VoiceOver reads the currency's full name, such as "499 Indian rupees", and a range and a period in the kit's words,
/// such as "From 500 Indian rupees to 800 Indian rupees a month". Where the app animates a change of the amount, its
/// digits roll to the next, up or down as it moves; they change in place where motion is reduced. The view only draws,
/// and writes nothing to the log.
///
/// ```swift
/// PriceText(product.price)
/// PriceText(product.price, emphasis: .prominent)
/// PriceText(pack.price, unitPrice: PriceText.UnitPrice(pack.pricePer100Grams, per: Text("100 g")))
/// PriceText(wallet.balance, zero: .amount)                     // ₹0, where "Free" would be wrong
/// PriceText(Pricing(amount: 15_000, currencyCode: "INR", period: .month)) // ₹15,000/month
/// ```
///
/// Don't use it to work out a price, such as a total or a discount: give it the amount the app worked out.
///
/// - Made of: `Text` in the price or title role, and the unit price in the secondary role.
/// - Used by: ``OriginalPriceText``'s format, ``PriceLabel``, ``DeliveryPromiseLine``'s fees, ``CartRow``'s extras,
///   ``BidPanel``'s highest bid, ``BidHistoryList``'s bids,
///   ``SwatchPicker``'s tiles,
///   ``BundlePicker``'s rows,
///   ``ChipGroup``'s option prices,
///   ``ThreadRow``'s subject,
///   and an app's prices.
public struct PriceText: View {
    /// How much a price stands out.
    public enum Emphasis: Sendable, Hashable, CaseIterable {
        /// As a price in a list, a row or a card: ``TextRole/price``.
        case regular
        /// As the main price on a product's page or a summary: the title's size and weight, digits of one width.
        case prominent

        /// The role the amount is drawn in.
        var role: TextRole {
            switch self {
            case .regular: .price
            case .prominent: .title
            }
        }
    }

    /// What an amount of zero reads.
    public enum Zero: Sendable, Hashable, CaseIterable {
        /// "Free", in success's text colour: something that costs nothing.
        case free
        /// The amount, as any other: "₹0", for a balance, a fee line or a total.
        case amount
    }

    /// The price of one unit of what's sold, such as ₹99 for 100 g, shown after the amount to pay so people can
    /// compare packs of different sizes.
    public struct UnitPrice: Sendable, Equatable {
        /// The price of one unit.
        public var price: Price
        /// The unit, in the app's words, such as "100 g", "1 kg" or "wash".
        public var unit: Text

        /// Creates a unit price.
        ///
        /// - Parameters:
        ///   - price: The price of one unit.
        ///   - unit: The unit, in the app's words, such as "100 g"; a measurement can be formatted for the locale
        ///     with `Text(measurement, format: .measurement(width: .abbreviated))`.
        public init(_ price: Price, per unit: Text) {
            self.price = price
            self.unit = unit
        }
    }

    private let pricing: Pricing
    private let emphasis: Emphasis
    private let unitPrice: UnitPrice?
    private let zero: Zero
    private var amountTone: Tone?

    /// Creates the text of a price.
    ///
    /// - Parameters:
    ///   - price: What to pay.
    ///   - emphasis: How much the price stands out; regular by default.
    ///   - unitPrice: The price of one unit, shown after it; none by default.
    ///   - zero: What an amount of zero reads: "Free" by default, or the amount.
    public init(_ price: Price, emphasis: Emphasis = .regular, unitPrice: UnitPrice? = nil, zero: Zero = .free) {
        self.pricing = Pricing(price)
        self.emphasis = emphasis
        self.unitPrice = unitPrice
        self.zero = zero
    }

    /// Creates the text of how something is priced: one price, or a range, paid once or per period.
    ///
    /// A range shows its two ends, lowest first, "₹500 – ₹800"; a period follows the amount or the range,
    /// "₹15,000/month"; and each is written as an amount, never "Free". One price paid once shows as
    /// ``init(_:emphasis:unitPrice:zero:)`` shows a price.
    ///
    /// - Parameters:
    ///   - pricing: How it's priced.
    ///   - emphasis: How much the price stands out; regular by default.
    public init(_ pricing: Pricing, emphasis: Emphasis = .regular) {
        self.pricing = pricing
        self.emphasis = emphasis
        self.unitPrice = nil
        self.zero = .free
    }

    /// Creates the text of a price whose amount is drawn in `amountTone`'s text colour, as a price label draws a deal;
    /// in its role's colour where `amountTone` is nil.
    init(_ price: Price, emphasis: Emphasis, unitPrice: UnitPrice?, zero: Zero, amountTone: Tone?) {
        self.init(price, emphasis: emphasis, unitPrice: unitPrice, zero: zero)
        self.amountTone = amountTone
    }

    @Environment(\.resolvedTheme) private var theme

    /// The price.
    public var body: some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.xSmall,
            stackedSpacing: theme.spacing.xxSmall
        )
        layout {
            amount
            if let unitPrice {
                PriceFormat.unitPriceText(unitPrice)
                    .textRole(.secondary)
                    .viewAccessibility(PriceFormat.unitPriceAccessibility(unitPrice))
            }
        }
        .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of a price: one element, the amount in words, then the unit price, if there is one.
    static let accessibility = ViewAccessibility(element: .combined)

    @ViewBuilder private var amount: some View {
        if let price = pricing.single, PriceFormat.showsFree(price, zero: zero) {
            PriceFormat.free
                .foregroundStyle(theme.palette.success.text)
                .textRole(emphasis.role)
        } else {
            PriceFormat.pricingText(pricing)
                .monospacedDigit()
                .motionNumberChange(PriceFormat.rollingValue(of: pricing))
                .textLook(TextLook(emphasis.role, coloring: amountTone.map { .tone($0) }))
                .viewAccessibility(PriceFormat.pricingAccessibility(pricing))
        }
    }
}

/// How the kit writes an amount of money: the one owner of the rule, for every view that shows a ``Price``. A view
/// formats ``shownAmount(of:)`` in ``shownStyle(for:)``, and the same amount in ``spokenStyle(for:)`` for VoiceOver.
enum PriceFormat {
    /// The amount a view shows for `price`: its amount with only the digits it really has (``Price/settled(_:)``), so
    /// one that came through a `Double` shows as it was written.
    static func shownAmount(of price: Price) -> Decimal {
        Price.settled(price.amount)
    }

    /// The amount `pricing`'s digits roll by as it changes to the next, up or down as it moves: the amount shown, or
    /// the lowest end of a range, as its amount moves.
    static func rollingValue(of pricing: Pricing) -> Double {
        NSDecimalNumber(decimal: shownAmount(of: pricing.price)).doubleValue
    }

    /// The style the shown amount is written in: the currency's symbol, grouped as the locale groups numbers, with the
    /// digits ``fractionLength(of:)`` gives. SwiftUI gives it the environment's locale.
    static func shownStyle(for price: Price) -> Decimal.FormatStyle.Currency {
        Decimal.FormatStyle.Currency(code: price.currencyCode).precision(.fractionLength(fractionLength(of: price)))
    }

    /// How many digits after the decimal point `price` is written with: none for a whole amount, and otherwise the
    /// currency's minor units, or as many more as the amount has, so it's never rounded: 0 for ₹2,000, 2 for ₹499.50,
    /// 3 for ₹0.995. The one owner of money's digits, for every amount the kit writes.
    static func fractionLength(of price: Price) -> Int {
        let digits = fractionDigits(of: shownAmount(of: price))
        return digits == 0 ? 0 : max(digits, minorUnits(of: price.currencyCode))
    }

    /// The style VoiceOver reads the shown amount in: the same digits, with the currency's full name, such as
    /// "499 Indian rupees".
    static func spokenStyle(for price: Price) -> Decimal.FormatStyle.Currency {
        shownStyle(for: price).presentation(.fullName)
    }

    /// Whether `price` reads "Free": it costs nothing, and the view shows a zero as free.
    static func showsFree(_ price: Price, zero: PriceText.Zero) -> Bool {
        zero == .free && price.amount == 0
    }

    /// `price` as the value beside a label, such as a fee's or a total's: "Free" where `zero` shows nothing so, else
    /// the amount in ``shownStyle(for:)``. VoiceOver reads it by ``amountAccessibility(_:)``, never as drawn.
    static func shownValue(_ price: Price, zero: PriceText.Zero) -> Text {
        showsFree(price, zero: zero) ? free : Text(shownAmount(of: price), format: shownStyle(for: price))
    }

    /// `price` as VoiceOver hears it as the value beside a label, such as a fee's or an extra's: "Free" where `zero`
    /// shows nothing so, else the amount with its currency in words, as ``amountAccessibility(_:)`` reads it.
    static func spokenValue(_ price: Price, zero: PriceText.Zero = .free) -> ViewAccessibility.Words {
        if showsFree(price, zero: zero) {
            .given(free)
        } else {
            .formatted(shownAmount(of: price), format: spokenStyle(for: price))
        }
    }

    /// How many digits after the decimal point `amount` needs to be written exactly: none for a whole amount, 1 for
    /// 499.50, 3 for 0.995.
    static func fractionDigits(of amount: Decimal) -> Int {
        var exact = amount
        var rounded = Decimal()
        for digits in 0..<max(-amount.exponent, 0) {
            NSDecimalRound(&rounded, &exact, digits, .plain)
            if rounded == amount { return digits }
        }
        return max(-amount.exponent, 0)
    }

    /// The digits after the decimal point the currency's amounts are written with, from the system's currency data:
    /// 2 for the rupee and the dollar, 0 for the yen, 3 for the Kuwaiti dinar. A code the system doesn't list is
    /// written with 2, as the system's formatter writes one. It's looked up in a table, never with a formatter made
    /// while a view draws.
    static func minorUnits(of currencyCode: String) -> Int {
        minorUnitsByCurrency[currencyCode.uppercased()] ?? defaultMinorUnits
    }

    /// The digits a currency the system doesn't list is written with.
    static let defaultMinorUnits = 2

    /// Every ISO currency's minor units, read once from the system's currency data, the first time a price is drawn:
    /// a constant table, like the system's own, that no view changes.
    private static let minorUnitsByCurrency: [String: Int] = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en")
        formatter.numberStyle = .currency
        var table: [String: Int] = [:]
        for currency in Locale.Currency.isoCurrencies {
            formatter.currencyCode = currency.identifier
            table[currency.identifier] = formatter.maximumFractionDigits
        }
        return table
    }()

    /// "₹499 – ₹899": a range of prices as it's shown, `lowest` first, each written as ``shownStyle(for:)`` writes an
    /// amount, and a zero as the amount, never "Free": a range's lowest end costs something too.
    static func rangeText(from lowest: Price, to highest: Price) -> Text {
        KitWords.range(
            Text(shownAmount(of: lowest), format: shownStyle(for: lowest)),
            Text(shownAmount(of: highest), format: shownStyle(for: highest))
        )
    }

    /// What VoiceOver hears of a range of prices, in the kit's words for a range
    /// (``KitWords/spokenRange(_:format:_:format:)``), each end as every price is read: "From 499 Indian rupees to
    /// 899 Indian rupees".
    static func rangeAccessibility(from lowest: Price, to highest: Price) -> ViewAccessibility {
        ViewAccessibility(label: .words(.kit(KitWords.spokenRange(
            shownAmount(of: lowest),
            format: spokenStyle(for: lowest),
            shownAmount(of: highest),
            format: spokenStyle(for: highest)
        ))))
    }

    /// "Free", for an amount of zero.
    static var free: Text {
        Text("Free", bundle: #bundle, comment: "A price of zero: what costs nothing.")
    }

    /// "₹99/100 g": a unit price as it's shown.
    static func unitPriceText(_ unitPrice: PriceText.UnitPrice) -> Text {
        Text(
            "\(shownAmount(of: unitPrice.price), format: shownStyle(for: unitPrice.price))/\(unitPrice.unit)",
            bundle: #bundle,
            comment: "A unit price shown after a price: one unit's price, a slash, then the unit: ₹99/100 g."
        )
    }

    /// What VoiceOver hears of an amount: the amount with its currency in words, such as "499.50 Indian rupees". "Free"
    /// is read as it shows.
    static func amountAccessibility(_ price: Price) -> ViewAccessibility {
        ViewAccessibility(label: .words(.formatted(shownAmount(of: price), format: spokenStyle(for: price))))
    }

    /// `price` as VoiceOver reads it among other words, such as after an option's name: "79,900 Indian rupees".
    static func spokenAmount(_ price: Price) -> Text {
        Text(shownAmount(of: price), format: spokenStyle(for: price))
    }

    /// What VoiceOver hears of a unit price: the unit's price in words, then the unit: "99 rupees per 100 g".
    static func unitPriceAccessibility(_ unitPrice: PriceText.UnitPrice) -> ViewAccessibility {
        ViewAccessibility(label: .words(.given(spokenUnitPrice(unitPrice))))
    }

    /// "99 Indian rupees per 100 g": a unit price as VoiceOver reads it.
    static func spokenUnitPrice(_ unitPrice: PriceText.UnitPrice) -> Text {
        Text(
            "\(shownAmount(of: unitPrice.price), format: spokenStyle(for: unitPrice.price)) per \(unitPrice.unit)",
            bundle: #bundle,
            comment: "VoiceOver's reading of a unit price: one unit's price, then the unit: 99 rupees per 100 g."
        )
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            PriceText(Price(amount: 100_000, currencyCode: "INR"))
            PriceText(Price(amount: Decimal(49_950) / 100, currencyCode: "INR"), emphasis: .prominent)
            PriceText(Price(amount: 0, currencyCode: "INR"))
            PriceText(Price(amount: 0, currencyCode: "INR"), zero: .amount)
            PriceText(
                Price(amount: 249, currencyCode: "INR"),
                unitPrice: PriceText.UnitPrice(Price(amount: 99, currencyCode: "INR"), per: Text(verbatim: "100 g"))
            )
        }
    }
}
