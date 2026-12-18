import Foundation

/// How a range facet's numbers are written, as its ``FilterFacet/RangeFormat`` says, from the `Double`s its slider
/// moves through: plain numbers, money as the kit writes every price (``PriceFormat``), percentages, and lengths in
/// the units the reader's locale uses. A format style, so SwiftUI writes it in the environment's locale. Its spoken
/// reading is what VoiceOver hears of the same numbers: money with its currency's name, as every price is read, and
/// lengths with their units in full.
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

    /// Who the numbers are written for.
    enum Reading: Codable, Hashable, Sendable {
        /// The eye, over a slider's track: "₹1,000", "170 cm".
        case shown
        /// VoiceOver, as a slider's thumb's value: "1,000 Indian rupees", "170 centimeters".
        case spoken
    }

    /// What the numbers are.
    var unit: Unit
    /// Who the numbers are written for.
    var reading: Reading
    /// The locale the numbers are written in.
    var locale: Locale

    /// The style for a facet's `format`, read as `reading` says, in `locale`.
    init(_ format: FilterFacet.RangeFormat, reading: Reading = .shown, locale: Locale = .autoupdatingCurrent) {
        unit = switch format {
        case .number: .number
        case .currency(let code): .currency(code: code)
        case .percent: .percent
        case .length(let unit, let usage): .length(one: Measurement(value: 1, unit: unit), usage: usage)
        }
        self.reading = reading
        self.locale = locale
    }

    /// `value` written as its facet's numbers are: "2,000", "₹1,00,000", "₹499.50", "10%", "170 cm"; or, spoken,
    /// "1,00,000 Indian rupees" and "170 centimeters", the plain numbers and percentages as they show.
    func format(_ value: Double) -> String {
        switch unit {
        case .number:
            FloatingPointFormatStyle<Double>(locale: locale).format(value)
        case .currency(let code):
            Self.money(value, code: code, reading: reading, locale: locale)
        case .percent:
            FloatingPointFormatStyle<Double>.Percent(locale: locale).format(value)
        case .length(let one, let usage):
            Measurement<UnitLength>.FormatStyle(
                width: reading == .spoken ? .wide : .abbreviated,
                locale: locale,
                usage: usage
            )
            .format(one * value)
        }
    }

    /// The style, writing in `locale`.
    func locale(_ locale: Locale) -> FacetValueStyle {
        var style = self
        style.locale = locale
        return style
    }

    /// `value` in the currency `code` as every price is written, whole amounts without minor units, and read as every
    /// price is read: with the currency's symbol, or spoken with its name.
    private static func money(_ value: Double, code: String, reading: Reading, locale: Locale) -> String {
        let price = Price(amount: FacetSectionLook.decimal(value), currencyCode: code)
        let style = switch reading {
        case .shown: PriceFormat.shownStyle(for: price)
        case .spoken: PriceFormat.spokenStyle(for: price)
        }
        return style.locale(locale).format(PriceFormat.shownAmount(of: price))
    }
}
