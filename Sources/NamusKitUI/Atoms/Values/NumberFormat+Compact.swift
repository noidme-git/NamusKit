import Foundation
import SwiftUI

extension NumberFormat {
    /// "₹1L – 3L": a range of money in the currency `currencyCode`, each end in the locale's compact form, as the
    /// formatter writes it with its own spacing, and the currency's symbol once: on the first end where the locale
    /// writes the symbol before the number, on the last where it writes it after, "1 k – 3 k €". A filter's quick chip
    /// and token show a money range so, where the full amounts wouldn't fit; VoiceOver reads both amounts in full, as
    /// ``NumberFormat/Style/spoken`` writes them.
    ///
    /// Pure value code: it writes nothing to the log.
    static func compactRange(_ lower: Double, _ upper: Double, currencyCode: String) -> Text {
        KitWords.range(
            Text(lower, format: CompactMoneyStyle(currencyCode: currencyCode, end: .lower)),
            Text(upper, format: CompactMoneyStyle(currencyCode: currencyCode, end: .upper))
        )
    }

    /// One end of a compact range of money: the amount in the locale's compact currency form, "₹1L", with the
    /// currency's symbol only on the end that carries it in the locale, and without it, "3L", on the other. The symbol
    /// is found by the formatter's own mark on it, never by its characters, and the space the formatter puts between
    /// the symbol and the number goes with it. A format style, so SwiftUI writes it in the environment's locale.
    struct CompactMoneyStyle: FormatStyle, Sendable {
        /// Which end of the range an amount is.
        enum End: Codable, Hashable, Sendable {
            /// The lowest: it carries the symbol where the locale writes it before the number.
            case lower
            /// The highest: it carries the symbol where the locale writes it after the number.
            case upper
        }

        /// The currency, an ISO 4217 code.
        var currencyCode: String
        /// Which end of the range it writes.
        var end: End
        /// The locale the amount is written in.
        var locale: Locale = .autoupdatingCurrent

        /// `value` in the currency's compact form, with the symbol where this end carries it.
        func format(_ value: Double) -> String {
            let style = FloatingPointFormatStyle<Double>.Currency(code: currencyCode, locale: locale)
                .notation(.compactName)
            var written = style.attributed.format(value)
            guard let symbol = written.runs[\.numberSymbol].first(where: { $0.0 == .currency })?.1 else {
                return String(written.characters)
            }
            let number = written.runs[\.numberPart].first { $0.0 != nil }?.1
            let isBefore = number.map { symbol.lowerBound < $0.lowerBound } ?? true
            guard isBefore != (end == .lower) else { return String(written.characters) }
            written.removeSubrange(Self.symbolWithItsSpace(symbol, isBefore: isBefore, in: written))
            return String(written.characters)
        }

        /// The style, writing in `locale`, as SwiftUI gives a `Text`'s format the environment's.
        func locale(_ locale: Locale) -> Self {
            var style = self
            style.locale = locale
            return style
        }

        /// The symbol's characters in `written`, with the space between them and the number: after them where the
        /// symbol comes first, before them where it comes after.
        private static func symbolWithItsSpace(
            _ symbol: Range<AttributedString.Index>,
            isBefore: Bool,
            in written: AttributedString
        ) -> Range<AttributedString.Index> {
            let characters = written.characters
            if isBefore {
                var upper = symbol.upperBound
                while upper < characters.endIndex, characters[upper].isWhitespace {
                    upper = characters.index(after: upper)
                }
                return symbol.lowerBound..<upper
            }
            var lower = symbol.lowerBound
            while lower > characters.startIndex, characters[characters.index(before: lower)].isWhitespace {
                lower = characters.index(before: lower)
            }
            return lower..<symbol.upperBound
        }
    }
}
