import SwiftUI

/// How the kit writes a ``Pricing``: one price as it writes any amount, a range in the kit's range words, and a period
/// after them, shown and read.
extension PriceFormat {
    /// "₹499", "₹500 – ₹800", "₹15,000/month", "₹500 – ₹800/month": `pricing` as it's shown. Its price is written as
    /// ``shownStyle(for:)`` writes an amount, a range as ``rangeText(from:to:)`` writes one, and a period after them in
    /// the kit's words (``KitWords/pricePerPeriod(_:_:)``).
    static func pricingText(_ pricing: Pricing) -> Text {
        let amounts = if let highest = pricing.highestPrice {
            rangeText(from: pricing.price, to: highest)
        } else {
            Text(shownAmount(of: pricing.price), format: shownStyle(for: pricing.price))
        }
        return pricing.period.map { KitWords.pricePerPeriod(amounts, $0) } ?? amounts
    }

    /// What VoiceOver hears of `pricing`: one price paid once as ``amountAccessibility(_:)`` reads an amount; a range
    /// or a price per period as ``PricingSpokenStyle`` writes it in the reader's locale, "From 500 Indian rupees to 800
    /// Indian rupees a month".
    static func pricingAccessibility(_ pricing: Pricing) -> ViewAccessibility {
        if let price = pricing.single {
            return amountAccessibility(price)
        }
        return ViewAccessibility(label: .words(.formatted(pricing, format: PricingSpokenStyle())))
    }
}

/// How VoiceOver reads a pricing: its amount, or its range in the kit's words, "From 500 Indian rupees to 800 Indian
/// rupees", each amount with its currency's full name as ``PriceFormat/spokenStyle(for:)`` writes it; then its period
/// in the kit's words, "a month". A format style, so the words are kept as the pricing and resolve in whichever locale
/// reads them, the amounts written in that locale too.
struct PricingSpokenStyle: FormatStyle {
    /// The locale the words are written in.
    var locale: Locale

    /// The style, in `locale`.
    init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
    }

    /// "From 500 Indian rupees to 800 Indian rupees a month": `pricing`'s amounts in words, then its period.
    func format(_ pricing: Pricing) -> String {
        let amounts = if let highest = pricing.highestPrice {
            resolved(KitWords.spokenRange(
                PriceFormat.shownAmount(of: pricing.price),
                format: spokenStyle(for: pricing.price),
                PriceFormat.shownAmount(of: highest),
                format: spokenStyle(for: highest)
            ))
        } else {
            spokenStyle(for: pricing.price).format(PriceFormat.shownAmount(of: pricing.price))
        }
        return pricing.period.map { resolved(KitWords.amountEachPeriod(amounts, $0)) } ?? amounts
    }

    /// The style, writing in `locale`.
    func locale(_ locale: Locale) -> PricingSpokenStyle {
        PricingSpokenStyle(locale: locale)
    }

    /// How VoiceOver reads `price`'s amount, in the style's locale.
    private func spokenStyle(for price: Price) -> Decimal.FormatStyle.Currency {
        PriceFormat.spokenStyle(for: price).locale(locale)
    }

    /// `words` as they read in the style's locale.
    private func resolved(_ words: LocalizedStringResource) -> String {
        var words = words
        words.locale = locale
        return String(localized: words)
    }
}
