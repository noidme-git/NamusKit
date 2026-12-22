import Foundation

extension NumberFormat {
    /// Writes numbers as their ``NumberFormat`` says, in the reader's locale: plain numbers grouped as the locale
    /// groups them, years whole and never grouped, money as the kit writes every price (``PriceText``), percentages,
    /// lengths and areas in the units the locale uses, and the app's own unit after the number. A format style, so
    /// SwiftUI writes it in the environment's locale.
    ///
    /// Its ``spoken`` form writes what VoiceOver reads of the same numbers: money with its currency's name, as every
    /// price is read, and lengths and areas with their units in full. The rest read as they show.
    ///
    /// ```swift
    /// Text(2015, format: NumberFormat.Style(.year))                            // 2015
    /// let area = NumberFormat.Style(.area(.squareFeet, usage: .asProvided))
    /// Text(1200, format: area)                                                 // 1,200 sq ft
    /// Text(1200, format: area.spoken)                                          // 1,200 square feet
    /// ```
    ///
    /// Pure value code: it writes nothing to the log.
    public struct Style: FormatStyle, Sendable {
        /// What the numbers are.
        var coded: Coded
        /// Whether it writes what VoiceOver reads.
        var isSpoken = false
        /// The locale the numbers are written in.
        var locale: Locale

        /// Creates the style.
        ///
        /// - Parameters:
        ///   - format: What the numbers are.
        ///   - locale: The locale they're written in; the person's by default. SwiftUI gives a `Text`'s format the
        ///     environment's.
        public init(_ format: NumberFormat, locale: Locale = .autoupdatingCurrent) {
            coded = Coded(format)
            self.locale = locale
        }

        /// The same style, writing what VoiceOver reads: "1,00,000 Indian rupees", "170 centimeters", "1,200 square
        /// feet"; plain numbers, years, percentages and the app's own units as they show.
        public var spoken: Style {
            var style = self
            style.isSpoken = true
            return style
        }

        /// `value` written as its format says: "2,000", "2015", "₹1,00,000", "₹499.50", "10%", "170 cm", "1,200 sq ft",
        /// "48 MP"; or, ``spoken``, "1,00,000 Indian rupees", "170 centimeters" and "1,200 square feet".
        public func format(_ value: Double) -> String {
            switch coded {
            case .number(let groupsDigits, let isWhole):
                let style = FloatingPointFormatStyle<Double>(locale: locale)
                    .grouping(groupsDigits ? .automatic : .never)
                return (isWhole ? style.precision(.fractionLength(0)) : style).format(value)
            case .currency(let code):
                return money(value, code: code)
            case .percent:
                return FloatingPointFormatStyle<Double>.Percent(locale: locale).format(value)
            case .length(let one, let usage):
                return Measurement<UnitLength>.FormatStyle(
                    width: isSpoken ? .wide : .abbreviated,
                    locale: locale,
                    usage: usage
                )
                .format(one * value)
            case .area(let one, let usage):
                return Measurement<UnitArea>.FormatStyle(
                    width: isSpoken ? .wide : .abbreviated,
                    locale: locale,
                    usage: usage
                )
                .format(one * value)
            case .unit(let symbol):
                let unit = Dimension(symbol: symbol, converter: UnitConverterLinear(coefficient: 1))
                return Measurement<Dimension>.FormatStyle(width: .abbreviated, locale: locale, usage: .asProvided)
                    .format(Measurement(value: value, unit: unit))
            }
        }

        /// The style, writing in `locale`, as SwiftUI gives a `Text`'s format the environment's.
        public func locale(_ locale: Locale) -> Style {
            var style = self
            style.locale = locale
            return style
        }

        /// `value` in the currency `code` as every price is written, with only the digits it really has and whole
        /// amounts without minor units, and read as every price is read: with the currency's symbol, or spoken with
        /// its name.
        private func money(_ value: Double, code: String) -> String {
            let price = Price(amount: Decimal(value), currencyCode: code)
            let style = isSpoken ? PriceFormat.spokenStyle(for: price) : PriceFormat.shownStyle(for: price)
            return style.locale(locale).format(PriceFormat.shownAmount(of: price))
        }
    }

    /// A format as its ``Style`` keeps it: `Codable`, as every format style is, so a unit of measure is kept as a
    /// measurement of one of it.
    enum Coded: Codable, Hashable, Sendable {
        /// Plain numbers: their digits grouped or not, and whole or with the digits they have.
        case number(groupsDigits: Bool, isWhole: Bool)
        /// Money in the currency `code`, in its main unit.
        case currency(code: String)
        /// Fractions written as percentages.
        case percent
        /// Lengths: a value times `one`, a length of one of the format's units, written for `usage`.
        case length(one: Measurement<UnitLength>, usage: MeasurementFormatUnitUsage<UnitLength>)
        /// Areas: a value times `one`, an area of one of the format's units, written for `usage`.
        case area(one: Measurement<UnitArea>, usage: MeasurementFormatUnitUsage<UnitArea>)
        /// Numbers in the app's own unit, `symbol`, written after them.
        case unit(symbol: String)

        /// `format` as a style keeps it: a plain number or a year by the format's rules for its digits.
        init(_ format: NumberFormat) {
            self = switch format {
            case .number, .year: .number(groupsDigits: format.groupsDigits, isWhole: format.isWhole)
            case .currency(let code): .currency(code: code)
            case .percent: .percent
            case .length(let unit, let usage): .length(one: Measurement(value: 1, unit: unit), usage: usage)
            case .area(let unit, let usage): .area(one: Measurement(value: 1, unit: unit), usage: usage)
            case .unit(let symbol): .unit(symbol: symbol)
            }
        }
    }
}
