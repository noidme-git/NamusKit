import Foundation
import Testing
@testable import NamusKitUI

/// What a person types into a form field's value form: the digits of any script, one decimal separator where a
/// fraction is taken, and no more fraction digits than the format allows; the value it holds, how it's written once the
/// person leaves the field, and the symbol or unit beside the digits. Every case names its locale, never the current.
struct NumberEntryTests {
    static let enUS = Locale(identifier: "en_US")
    static let enIN = Locale(identifier: "en_IN")
    static let deDE = Locale(identifier: "de_DE")

    static let rupees = NumberEntry(format: .currency(code: "INR"), fractionDigits: nil)
    static let plain = NumberEntry(format: .number, fractionDigits: nil)
    static let year = NumberEntry(format: .year, fractionDigits: nil)
    static let percent = NumberEntry(format: .percent, fractionDigits: nil)
    static let squareFeet = NumberEntry(format: .area(.squareFeet), fractionDigits: nil)

    @Test("Typing keeps the digits and one separator, drops the rest, and a third digit after the point for money")
    func takesMoney() {
        let taken = Self.rupees.take("1,2a3.456", in: Self.enUS)
        #expect(taken.text == "123.45")
        #expect(taken.value == Decimal(string: "123.45"))
        #expect(taken.wasTrimmed)
        let clean = Self.rupees.take("123.4", in: Self.enUS)
        #expect(clean == NumberEntry.Taken(text: "123.4", value: Decimal(string: "123.4"), wasTrimmed: false))
    }

    @Test("Typing follows the locale's separator: a German point groups, its comma is the decimal one")
    func takesTheLocalesSeparator() {
        let taken = Self.plain.take("1.234,5", in: Self.deDE)
        #expect(taken.text == "1234,5")
        #expect(taken.value == Decimal(string: "1234.5"))
        #expect(Self.plain.take("1,500", in: Self.enUS).text == "1500", "pasted in en_US, as it reads it")
        #expect(Self.plain.take("1.500", in: Self.deDE).text == "1500", "pasted in de_DE, as it reads it")
        #expect(Self.plain.take("1.2.3", in: Self.enUS).text == "1.23", "a second separator goes")
    }

    @Test("Typing takes the digits of any script, and keeps them as typed")
    func takesAnyScript() throws {
        let devanagari = Self.plain.take("१२३", in: Locale(identifier: "hi_IN"))
        #expect(devanagari.text == "१२३")
        #expect(devanagari.value == 123)
        #expect(!devanagari.wasTrimmed)
        let arabicLocale = Locale(identifier: "ar")
        let separator = try #require(arabicLocale.decimalSeparator)
        let arabic = Self.plain.take("١٢\(separator)٥", in: arabicLocale)
        #expect(arabic.value == Decimal(string: "12.5"))
    }

    @Test("A year, yen and a whole number take no separator")
    func wholeNumbers() {
        let year = Self.year.take("2,015", in: Self.enUS)
        #expect(year.text == "2015")
        #expect(year.wasTrimmed)
        #expect(!Self.year.takesFraction)
        let yen = NumberEntry(format: .currency(code: "JPY"), fractionDigits: nil)
        #expect(yen.take("12.5", in: Self.enUS).text == "125")
        let whole = NumberEntry(format: .number, fractionDigits: 0)
        #expect(whole.take("4.5", in: Self.enUS).text == "45")
    }

    @Test("Twenty digits pasted keep eighteen")
    func mostDigits() {
        let taken = Self.plain.take(String(repeating: "9", count: 20), in: Self.enUS)
        #expect(taken.text == String(repeating: "9", count: NumberEntry.maximumDigits))
        #expect(NumberEntry.maximumDigits == 18)
        #expect(taken.wasTrimmed)
    }

    @Test("The digits after the point are money's minor units, none for a year, any for the rest, or the app's")
    func fractionDigits() {
        #expect(Self.rupees.fractionDigits == 2)
        #expect(NumberEntry(format: .currency(code: "JPY"), fractionDigits: nil).fractionDigits == 0)
        #expect(NumberEntry(format: .currency(code: "KWD"), fractionDigits: nil).fractionDigits == 3)
        #expect(Self.year.fractionDigits == 0)
        #expect(Self.plain.fractionDigits == nil)
        #expect(NumberEntry(format: .currency(code: "INR"), fractionDigits: 0).fractionDigits == 0, "the app's")
        #expect(Self.rupees.takesFraction)
        #expect(Self.plain.takesFraction)
        #expect(!NumberEntry(format: .number, fractionDigits: 0).takesFraction)
    }

    @Test("The value of what's typed: a percentage as a fraction; nothing for no digits")
    func values() {
        #expect(Self.percent.value(of: "15", in: Self.enUS) == Decimal(string: "0.15"))
        #expect(Self.plain.value(of: "", in: Self.enUS) == nil)
        #expect(Self.plain.value(of: ".", in: Self.enUS) == nil)
        #expect(Self.plain.value(of: "12.", in: Self.enUS) == 12)
    }

    @Test("Once the person leaves it, a number is written as the locale groups it, a year never grouped")
    func written() {
        #expect(Self.rupees.written(2_225_000, in: Self.enIN) == "22,25,000")
        #expect(Self.rupees.written(2_225_000, in: Self.enUS) == "2,225,000")
        #expect(Self.rupees.written(Decimal(string: "499.5")!, in: Self.enUS) == "499.50")
        #expect(Self.rupees.written(2_000, in: Self.enUS) == "2,000")
        #expect(Self.year.written(2_015, in: Self.enUS) == "2015")
        #expect(Self.percent.written(Decimal(string: "0.155")!, in: Self.enUS) == "15.5")
        #expect(Self.squareFeet.written(1_200, in: Self.enUS) == "1,200")
    }

    @Test("While it's typed in, a number has no groups, in the locale's digits and separator")
    func typing() {
        #expect(Self.rupees.typing(2_225_000, in: Self.enIN) == "2225000")
        #expect(Self.rupees.typing(Decimal(string: "499.5")!, in: Self.enUS) == "499.5")
        #expect(Self.plain.typing(Decimal(string: "1234.5")!, in: Self.deDE) == "1234,5")
        #expect(Self.percent.typing(Decimal(string: "0.15")!, in: Self.enUS) == "15")
    }

    @Test("A value the field already holds keeps what's typed; another shows typed or written as the field is")
    func textForValue() {
        #expect(Self.plain.text(for: 12, after: "12.", isTyping: true, in: Self.enUS) == nil, "12. stays")
        #expect(Self.plain.text(for: 2_000, after: "", isTyping: false, in: Self.enUS) == "2,000")
        #expect(Self.plain.text(for: 2_000, after: "", isTyping: true, in: Self.enUS) == "2000")
        #expect(Self.plain.text(for: nil, after: "12", isTyping: false, in: Self.enUS) == "")
        #expect(Self.plain.text(for: 2_000, after: "2,000", isTyping: false, in: Self.enUS) == nil)
    }

    @Test("Text that holds no number, a lone separator, stays while it's typed and goes once the person leaves")
    func textHoldingNoNumber() {
        #expect(Self.plain.text(for: nil, after: ".", isTyping: true, in: Self.enUS) == nil, ". stays while typed")
        #expect(Self.plain.text(for: nil, after: ".", isTyping: false, in: Self.enUS) == "")
        let arabic = Locale(identifier: "ar_EG")
        #expect(Self.rupees.text(for: nil, after: "٫", isTyping: false, in: arabic) == "")
        #expect(Self.plain.text(for: nil, after: "", isTyping: false, in: Self.enUS) == nil, "nothing to take away")
    }

    @Test("As the person starts typing a number it's ungrouped, as they leave it's written, and with none no text")
    func rewritten() {
        #expect(Self.rupees.text(for: 2_225_000, isTyping: true, in: Self.enIN) == "2225000")
        #expect(Self.rupees.text(for: 2_225_000, isTyping: false, in: Self.enIN) == "22,25,000")
        #expect(Self.plain.text(for: nil, isTyping: false, in: Self.enUS) == "")
        #expect(Self.plain.text(for: nil, isTyping: true, in: Self.enUS) == "")
    }

    @Test("Money's symbol sits on the side the locale writes it, read by the currency's name")
    func moneyAffix() throws {
        let rupee = try #require(Self.rupees.affix(in: Self.enIN))
        #expect(rupee == NumberAffix(symbol: "₹", isLeading: true, spokenName: "Indian rupees"))
        let euro = try #require(NumberEntry(format: .currency(code: "EUR"), fractionDigits: nil)
            .affix(in: Locale(identifier: "fr_FR")))
        #expect(euro.symbol == "€")
        #expect(!euro.isLeading)
    }

    @Test("A percentage's sign and a unit sit after the digits; a number and a year have none")
    func otherAffixes() throws {
        let percent = try #require(Self.percent.affix(in: Self.enUS))
        #expect(percent.symbol == "%")
        #expect(!percent.isLeading)
        let area = try #require(Self.squareFeet.affix(in: Self.enUS))
        #expect(area == NumberAffix(symbol: "sq ft", isLeading: false, spokenName: "square feet"))
        let own = try #require(NumberEntry(format: .unit(symbol: "MP"), fractionDigits: nil).affix(in: Self.enUS))
        #expect(own == NumberAffix(symbol: "MP", isLeading: false, spokenName: "MP"))
        #expect(Self.plain.affix(in: Self.enUS) == nil)
        #expect(Self.year.affix(in: Self.enUS) == nil)
    }

    @Test("No affix keeps a space or a bidirectional mark")
    func affixesAreBare() {
        let marks: Set<Character> = ["\u{200E}", "\u{200F}", "\u{061C}", " ", "\u{00A0}", "\u{202F}"]
        let euros = NumberEntry(format: .currency(code: "EUR"), fractionDigits: nil)
        let entries = [Self.rupees, Self.percent, Self.squareFeet, euros]
        let locales = ["en_US", "en_IN", "fr_FR", "ar", "he"].map(Locale.init(identifier:))
        for locale in locales {
            for entry in entries {
                guard let affix = entry.affix(in: locale) else { continue }
                #expect(!affix.symbol.isEmpty)
                #expect(affix.symbol.first.map { !marks.contains($0) } ?? false, "\(locale.identifier)")
                #expect(affix.symbol.last.map { !marks.contains($0) } ?? false, "\(locale.identifier)")
                #expect(!affix.symbol.contains("\u{200E}") && !affix.symbol.contains("\u{200F}"))
            }
        }
    }
}
