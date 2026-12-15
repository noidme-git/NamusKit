import Foundation

/// How a range facet's numbers are written, as its ``FilterFacet/RangeFormat`` says, from the `Double`s its slider
/// moves through: plain numbers, money as the kit writes every price (``PriceFormat``), percentages, and lengths in
/// the units the reader's locale uses. A format style, so SwiftUI writes it in the environment's locale.
///
/// Pure value code: it writes nothing to the log.
struct FacetValueStyle: FormatStyle {
    /// What the numbers are.
    enum Unit: Codable, Hashable, Sendable {
        /// Plain numbers.
        case number
        /// Money in the currency `code`, in its main unit.
        case currency(code: String)
        /// Fractions written as percentages.
        case percent
        /// Lengths: a value times `one`, a length of one of the facet's units, written for `usage`.
        case length(one: Measurement<UnitLength>, usage: MeasurementFormatUnitUsage<UnitLength>)
    }

    /// What the numbers are.
    var unit: Unit
    /// The locale the numbers are written in.
    var locale: Locale

    /// The style for a facet's `format`, in `locale`.
    init(_ format: FilterFacet.RangeFormat, locale: Locale = .autoupdatingCurrent) {
        unit = switch format {
        case .number: .number
        case .currency(let code): .currency(code: code)
        case .percent: .percent
        case .length(let unit, let usage): .length(one: Measurement(value: 1, unit: unit), usage: usage)
        }
        self.locale = locale
    }

    /// `value` written as its facet's numbers are: "2,000", "₹1,00,000", "₹499.50", "10%", "170 cm".
    func format(_ value: Double) -> String {
        switch unit {
        case .number:
            FloatingPointFormatStyle<Double>(locale: locale).format(value)
        case .currency(let code):
            Self.money(value, code: code, locale: locale)
        case .percent:
            FloatingPointFormatStyle<Double>.Percent(locale: locale).format(value)
        case .length(let one, let usage):
            Measurement<UnitLength>.FormatStyle(width: .abbreviated, locale: locale, usage: usage).format(one * value)
        }
    }

    /// The style, writing in `locale`.
    func locale(_ locale: Locale) -> FacetValueStyle {
        var style = self
        style.locale = locale
        return style
    }

    /// `value` in the currency `code` as every price is written: whole amounts without minor units.
    private static func money(_ value: Double, code: String, locale: Locale) -> String {
        let price = Price(amount: FacetSectionLook.decimal(value), currencyCode: code)
        return PriceFormat.shownStyle(for: price).locale(locale).format(PriceFormat.shownAmount(of: price))
    }
}
