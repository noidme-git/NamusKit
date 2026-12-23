import Foundation

/// What a person types into a form field's value form, kept to a number in the locale: the one owner of typing
/// numbers, for a ``FormField`` given a value.
///
/// Typing keeps the decimal digits of any script, as typed, and the locale's decimal separator once where a fraction
/// is taken, with no more digits after it than the format allows; it drops everything else, grouping separators,
/// letters, signs and spaces, and digits past ``maximumDigits``, never rounding. Pasted text is read as the locale
/// reads it: "1,500" pasted in American English and "1.500" in German both give 1500. Lengths and areas are typed in
/// the format's own unit.
///
/// Pure value code: the field writes what it drops to the log.
struct NumberEntry: Equatable {
    /// What the number is.
    let format: NumberFormat
    /// The most digits after the separator; nil for any.
    let fractionDigits: Int?
    /// The most digits in all; more pasted are dropped.
    static let maximumDigits = 18

    /// An entry for numbers in `format`, with the app's `given` digits after the separator, else the format's: the
    /// currency's minor units for money, none for a year, any for the rest.
    init(format: NumberFormat, fractionDigits given: Int?) {
        self.format = format
        if let given {
            fractionDigits = max(given, 0)
        } else if case .currency(let code) = format {
            fractionDigits = PriceFormat.minorUnits(of: code)
        } else {
            fractionDigits = format.isWhole ? 0 : nil
        }
    }

    /// Whether a fraction can be typed: the keyboard has a separator only then.
    var takesFraction: Bool {
        fractionDigits != 0
    }

    /// What a change of the typed text leaves: its text, its value, and whether anything was dropped.
    struct Taken: Equatable {
        /// The text kept, as typed.
        let text: String
        /// The number it holds; nil for none.
        let value: Decimal?
        /// Whether anything typed was dropped.
        let wasTrimmed: Bool
    }

    /// What `typed` leaves in `locale`, by the entry's rules.
    func take(_ typed: String, in locale: Locale) -> Taken {
        let separator = Self.separator(in: locale)
        var text = ""
        var digits = 0
        // The digits after the separator; nil before it.
        var fraction: Int?
        var wasTrimmed = false
        for character in typed {
            if Self.digit(of: character) != nil {
                let isPastFraction = fraction.map { count in fractionDigits.map { count >= $0 } ?? false } ?? false
                guard digits < Self.maximumDigits, !isPastFraction else {
                    wasTrimmed = true
                    continue
                }
                text.append(character)
                digits += 1
                fraction = fraction.map { $0 + 1 }
            } else if takesFraction, fraction == nil, character == separator {
                text.append(character)
                fraction = 0
            } else {
                wasTrimmed = true
            }
        }
        return Taken(text: text, value: value(of: text, in: locale), wasTrimmed: wasTrimmed)
    }

    /// The value `text` holds in `locale`: nil for no digits; a percentage over 100, so "15" is 0.15.
    func value(of text: String, in locale: Locale) -> Decimal? {
        let separator = Self.separator(in: locale)
        var plain = ""
        for character in text {
            if let digit = Self.digit(of: character) {
                plain += String(digit)
            } else if character == separator {
                plain += "."
            }
        }
        guard plain.contains(where: \.isNumber),
              let number = Decimal(string: plain, locale: Locale(identifier: "en_US_POSIX"))
        else { return nil }
        return isPercent ? number / 100 : number
    }

    /// `value` as it's typed: no grouping, the locale's digits and separator, a percentage times 100.
    func typing(_ value: Decimal, in locale: Locale) -> String {
        let shown = self.shown(value)
        return Decimal.FormatStyle(locale: locale)
            .grouping(.never)
            .precision(.fractionLength(PriceFormat.fractionDigits(of: shown)))
            .format(shown)
    }

    /// `value` as the field shows it while it isn't typed in, as ``writtenStyle(of:format:)`` writes it.
    func written(_ value: Decimal, in locale: Locale) -> String {
        let shown = self.shown(value)
        return Self.writtenStyle(of: shown, format: format).locale(locale).format(shown)
    }

    /// The text to show for `value`, which the app or the person set, after `typed`: nil to keep `typed`, where it's
    /// typed and holds the value, so "12." and a lone separator stay; else the field's text for the value,
    /// ``text(for:isTyping:in:)``, where it differs.
    func text(for value: Decimal?, after typed: String, isTyping: Bool, in locale: Locale) -> String? {
        if isTyping, self.value(of: typed, in: locale) == value {
            return nil
        }
        let text = text(for: value, isTyping: isTyping, in: locale)
        return text == typed ? nil : text
    }

    /// The field's text for `value`, as the person starts or stops typing in it, or its locale changes: the typing
    /// form while `isTyping`, else the written one; none for no value, so text that holds no number goes.
    func text(for value: Decimal?, isTyping: Bool, in locale: Locale) -> String {
        guard let value else { return "" }
        return isTyping ? typing(value, in: locale) : written(value, in: locale)
    }

    /// The style a number shown in the field is written in, with the locale SwiftUI gives: digits grouped as the
    /// locale groups them, but a year's; a whole number with no fraction; money with the digits
    /// ``PriceFormat/fractionLength(of:)`` gives; any other number with the digits it has. Digits alone: the
    /// currency's symbol or the unit is drawn beside them.
    static func writtenStyle(of shown: Decimal, format: NumberFormat) -> Decimal.FormatStyle {
        let digits = if case .currency(let code) = format {
            PriceFormat.fractionLength(of: Price(amount: shown, currencyCode: code))
        } else {
            PriceFormat.fractionDigits(of: Price.settled(shown))
        }
        return Decimal.FormatStyle()
            .grouping(format.groupsDigits ? .automatic : .never)
            .precision(.fractionLength(format.isWhole ? 0 : digits))
    }

    /// The symbol beside the digits, and its spoken name, as the format's own style writes them in `locale`; nil for
    /// a plain number or a year.
    func affix(in locale: Locale) -> NumberAffix? {
        switch format {
        case .number, .year:
            nil
        case .currency(let code):
            NumberAffix.currency(code: code, in: locale)
        case .percent:
            NumberAffix(
                outsideNumberIn: Decimal.FormatStyle.Percent(locale: locale).attributed.format(2),
                spokenName: nil
            )
        case .length(let unit, _):
            NumberAffix.measurement(Measurement(value: 2, unit: unit), in: locale)
        case .area(let unit, _):
            NumberAffix.measurement(Measurement(value: 2, unit: unit), in: locale)
        case .unit(let symbol):
            NumberAffix(symbol: symbol, isLeading: false, spokenName: symbol)
        }
    }

    /// Whether the numbers are fractions typed as percentages.
    private var isPercent: Bool {
        if case .percent = format { true } else { false }
    }

    /// `value` as the person sees it, with only the digits it really has (``Price/settled(_:)``): a percentage times
    /// 100.
    private func shown(_ value: Decimal) -> Decimal {
        Price.settled(isPercent ? value * 100 : value)
    }

    /// The locale's decimal separator, as one character.
    private static func separator(in locale: Locale) -> Character {
        locale.decimalSeparator.flatMap(\.first) ?? "."
    }

    /// The value of `character` where it's a decimal digit of any script, as Unicode's category Nd says; nil
    /// otherwise.
    private static func digit(of character: Character) -> Int? {
        guard character.unicodeScalars.count == 1,
              let scalar = character.unicodeScalars.first,
              scalar.properties.generalCategory == .decimalNumber
        else { return nil }
        return scalar.properties.numericValue.map(Int.init)
    }
}

/// The currency's symbol, the percent sign or a unit beside a value field's digits, and what VoiceOver calls it.
struct NumberAffix: Equatable {
    /// "₹", "%", "sq ft": as the locale writes it beside a number.
    let symbol: String
    /// Whether it comes before the digits in reading order, as "₹" does in English and "€" doesn't in French.
    let isLeading: Bool
    /// "Indian rupees", "%", "square feet".
    let spokenName: String

    /// An affix.
    init(symbol: String, isLeading: Bool, spokenName: String) {
        self.symbol = symbol
        self.isLeading = isLeading
        self.spokenName = spokenName
    }

    /// The affix of a number `written` by a format style: the text outside the number's own runs, its digits,
    /// groups and decimal separator, trimmed of spaces and bidirectional marks; nil where there's none. It leads where
    /// it begins before the first digit. Its spoken name is `spokenName`, else the symbol.
    init?(outsideNumberIn written: AttributedString, spokenName: String?) {
        var symbol = ""
        var isLeading = false
        var hasDigits = false
        for run in written.runs {
            let isNumber = run.numberPart != nil || run.numberSymbol == .groupingSeparator
                || run.numberSymbol == .decimalSeparator
            if isNumber {
                hasDigits = true
                continue
            }
            let words = String(written[run.range].characters)
            // A mark or a space before the digits only places them; words there lead.
            if !hasDigits, !Self.bare(words).isEmpty {
                isLeading = true
            }
            symbol += words
        }
        let bare = Self.bare(symbol)
        guard !bare.isEmpty else { return nil }
        self.init(symbol: bare, isLeading: isLeading, spokenName: spokenName ?? bare)
    }

    /// The symbol of money in `code`, beside two of it as `locale` writes it, read by the currency's name in full.
    static func currency(code: String, in locale: Locale) -> NumberAffix? {
        let style = Decimal.FormatStyle.Currency(code: code, locale: locale)
        let name = NumberAffix(outsideNumberIn: style.presentation(.fullName).attributed.format(2), spokenName: nil)
        return NumberAffix(
            outsideNumberIn: style.attributed.format(2),
            spokenName: name?.symbol ?? locale.localizedString(forCurrencyCode: code)
        )
    }

    /// The unit of `measurement`, as `locale` writes it abbreviated beside the number, read by its name in full.
    static func measurement<Unit: Dimension>(_ measurement: Measurement<Unit>, in locale: Locale) -> NumberAffix? {
        func unitWords(_ width: Measurement<Unit>.FormatStyle.UnitWidth) -> (text: String, isLeading: Bool)? {
            let written = Measurement<Unit>.FormatStyle(width: width, locale: locale, usage: .asProvided)
                .attributed
                .format(measurement)
            var leads = true
            for run in written.runs {
                if run.measurement == .unit {
                    return (bare(String(written[run.range].characters)), leads)
                }
                if run.measurement == .value {
                    leads = false
                }
            }
            return nil
        }
        guard let shown = unitWords(.abbreviated), !shown.text.isEmpty else { return nil }
        let spoken = unitWords(.wide)?.text
        return NumberAffix(symbol: shown.text, isLeading: shown.isLeading, spokenName: spoken ?? shown.text)
    }

    /// `text` without the spaces and bidirectional marks around and inside it that only place it beside the number.
    private static func bare(_ text: String) -> String {
        let marks: Set<Character> = ["\u{200E}", "\u{200F}", "\u{061C}"]
        return String(text.filter { !marks.contains($0) }).trimmingCharacters(in: .whitespaces)
    }
}
