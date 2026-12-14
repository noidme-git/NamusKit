import Foundation
import NamusKitLanguage
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// Values held to their declared types: numbers widen as formulas widen them, content text stays clean, and nothing
/// else converts.
struct ValueCoercionTests {
    let types = TypeCatalog()

    @Test func wholeNumbersWidenAndOnlyWholeValuesNarrow() {
        #expect(ValueCoercion.coerce(.integer(3), to: .number, in: types) == .number(3))
        #expect(ValueCoercion.coerce(.integer(3), to: .decimal, in: types) == .decimal(3))
        #expect(ValueCoercion.coerce(.number(4), to: .integer, in: types) == .integer(4))
        #expect(ValueCoercion.coerce(.number(4.5), to: .integer, in: types) == nil)
        #expect(ValueCoercion.coerce(.decimal(Decimal(string: "7.00") ?? 0), to: .integer, in: types) == .integer(7))
        #expect(ValueCoercion.coerce(.decimal(Decimal(string: "7.25") ?? 0), to: .integer, in: types) == nil)
        #expect(ValueCoercion.coerce(.number(.infinity), to: .number, in: types) == nil)
    }

    @Test func aWholeDecimalPastTwoToThe53IsTheSameWholeNumber() throws {
        let large = try #require(Decimal(string: "9007199254740993"))
        #expect(ValueCoercion.wholeNumber(of: large) == 9_007_199_254_740_993)
        let tooLarge = try #require(Decimal(string: "92233720368547758080"))
        #expect(ValueCoercion.wholeNumber(of: tooLarge) == nil)
        #expect(ValueCoercion.wholeNumber(of: Decimal(-12)) == -12)
    }

    /// An integer is a whole number within ±2⁵³: at the bound it fits, one past it fits no integer, however it came.
    @Test func anIntegerIsHeldWithinTwoToThe53() throws {
        let bound = 9_007_199_254_740_992
        #expect(ValueCoercion.coerce(.integer(bound), to: .integer, in: types) == .integer(bound))
        #expect(ValueCoercion.coerce(.integer(-bound), to: .integer, in: types) == .integer(-bound))
        #expect(ValueCoercion.coerce(.integer(bound + 1), to: .integer, in: types) == nil)
        #expect(ValueCoercion.coerce(.integer(-bound - 1), to: .integer, in: types) == nil)
        let past = try #require(Decimal(string: "9007199254740993"))
        #expect(ValueCoercion.coerce(.decimal(past), to: .integer, in: types) == nil)
        #expect(ValueCoercion.coerce(.list([.integer(1), .integer(bound + 1)]), to: .list(.integer), in: types) == nil)
    }

    /// A decimal is read with a point as its separator, as kept state and Swift's number text write it: the one helper
    /// every decimal read goes through names its own locale, never the device's.
    @Test(arguments: [
        ("12.50", Decimal(1_250) / 100),
        ("1e-7", Decimal(1) / 10_000_000),
        ("-0.5", Decimal(-5) / 10),
        ("1E+3", Decimal(1_000)),
        ("7", Decimal(7))
    ])
    func aDecimalIsReadWithAPointAsItsSeparator(_ text: String, _ expected: Decimal) {
        #expect(ValueCoercion.decimal(writtenAs: text) == expected)
    }

    /// Text a locale formats for people isn't a decimal as kept state writes it: refused, never read as its prefix
    /// (German `1.234,5` as 1.234, French `1 234,5` as 1). Foundation's own formatter writes each case, so it's the text
    /// a device in that locale really shows.
    @Test(arguments: ["de_DE", "fr_FR", "hi_IN", "ar_EG"])
    func textALocaleFormatsForPeopleIsRefused(_ locale: String) {
        let shown = (Decimal(12_345) / 10).formatted(.number.locale(Locale(identifier: locale)))
        #expect(ValueCoercion.decimal(writtenAs: shown) == nil, "\(locale) shows \(shown)")
    }

    /// Only the whole text is a decimal: Foundation's parser reads a prefix (`12abc` as 12, `1,5` as 1), which kept
    /// state, read back as untrusted, must never pass.
    @Test(arguments: ["12abc", "1,5", "  7", "7 ", "", "-", ".5", "5.", "1e", "1e+", "+1", "0x10", "1.2.3", "١٢"])
    func textThatIsntAWholeDecimalIsRefused(_ text: String) {
        #expect(ValueCoercion.decimal(writtenAs: text) == nil)
    }

    /// Every decimal reads back as itself from the text it writes, and every finite double from Swift's text of it.
    @Test func decimalsAndNumbersReadBackFromTheTextTheyWrite() throws {
        var generator = SeededRandomNumberGenerator(seed: 0x5EED)
        for _ in 0..<500 {
            let digits = Int.random(in: 0...999_999_999_999, using: &generator)
            let scale = Int.random(in: 0...8, using: &generator)
            var decimal = Decimal(digits)
            for _ in 0..<scale { decimal /= 10 }
            if Bool.random(using: &generator) { decimal.negate() }
            #expect(ValueCoercion.decimal(writtenAs: decimal.description) == decimal, "\(decimal)")
            let number = Double.random(in: -1e15...1e15, using: &generator) * (Bool.random(using: &generator) ? 1 : 1e-20)
            let read = try #require(ValueCoercion.decimal(writtenAs: String(number)), "\(number)")
            #expect(abs(NSDecimalNumber(decimal: read).doubleValue - number) <= abs(number) * 1e-12, "\(number)")
        }
        #expect(ValueCoercion.read(.number(2.5), as: .decimal, in: types) == .decimal(Decimal(25) / 10))
    }

    @Test func textMustBeCleanAndIdentifiersPlain() {
        #expect(ValueCoercion.coerce(.string("Hello"), to: .string, in: types) == .string("Hello"))
        #expect(ValueCoercion.coerce(.string("One\nTwo"), to: .string, in: types) == .string("One\nTwo"))
        #expect(ValueCoercion.coerce(.string("One\tTwo\r\n"), to: .string, in: types) == .string("One\tTwo\r\n"))
        #expect(ValueCoercion.coerce(.string("One\u{7}Two"), to: .string, in: types) == nil)
        #expect(ValueCoercion.coerce(.string("One\nTwo"), to: .id, in: types) == nil)
        #expect(ValueCoercion.coerce(.string("Hel\u{202E}lo"), to: .string, in: types) == nil)
        #expect(ValueCoercion.coerce(.string("a b"), to: .id, in: types) == nil)
        #expect(ValueCoercion.coerce(.string(String(repeating: "a", count: 129)), to: .id, in: types) == nil)
        #expect(ValueCoercion.coerce(.string("p-1"), to: .id, in: types) == .string("p-1"))
    }

    @Test func anIdentifierIsHeldToTheLengthTheAppWasValidatedWith() {
        var short = types
        short.identifierLength = 4
        #expect(ValueCoercion.coerce(.string("abcd"), to: .id, in: short) == .string("abcd"))
        #expect(ValueCoercion.coerce(.string("abcde"), to: .id, in: short) == nil)
        #expect(ValueCoercion.coerce(.string("abcde"), to: .id, in: types) == .string("abcde"))
    }

    @Test func nothingElseConverts() {
        #expect(ValueCoercion.coerce(.string("1"), to: .integer, in: types) == nil)
        #expect(ValueCoercion.coerce(.bool(true), to: .string, in: types) == nil)
        #expect(ValueCoercion.coerce(.string("x"), to: .text, in: types) == nil)
        #expect(ValueCoercion.coerce(.null, to: .string, in: types) == nil)
        #expect(ValueCoercion.coerce(.null, to: .optional(.string), in: types) == .null)
    }

    @Test func moneyNeedsACurrencyCodeAndImagesASecureURLOnAnImageHost() {
        let rupees = Value.money(amount: 499, currencyCode: "INR")
        #expect(ValueCoercion.coerce(rupees, to: .money, in: types) == rupees)
        #expect(ValueCoercion.coerce(.money(amount: 1, currencyCode: "inr"), to: .money, in: types) == nil)
        var hosted = types
        hosted.imageHosts = ["img.example"]
        let image = Value.record(["url": .string("https://img.example/a.jpg"), "label": .string("A mug"), "x": .integer(1)])
        #expect(ValueCoercion.coerce(image, to: .image, in: hosted) == .record([
            "url": .string("https://img.example/a.jpg"), "label": .string("A mug")
        ]))
        #expect(ValueCoercion.coerce(image, to: .image, in: types) == nil)
        #expect(ValueCoercion.coerce(.record(["url": .string("http://img.example/a.jpg")]), to: .image, in: hosted) == nil)
        #expect(ValueCoercion.coerce(.record(["url": .string("https://img.example/a.jpg")]), to: .image, in: hosted)
            == .record(["url": .string("https://img.example/a.jpg"), "label": .null]))
    }

    @Test func aListFitsOnlyWhenEveryItemDoes() {
        #expect(ValueCoercion.coerce(.list([.integer(1), .number(2)]), to: .list(.integer), in: types)
            == .list([.integer(1), .integer(2)]))
        #expect(ValueCoercion.coerce(.list([.integer(1), .number(2.5)]), to: .list(.integer), in: types) == nil)
    }

    @Test func literalsReadAsTheirDeclaredType() {
        #expect(ValueCoercion.read(.string("499.00"), as: .decimal, in: types) == .decimal(Decimal(string: "499.00") ?? 0))
        #expect(ValueCoercion.read(.string("PT1H30M"), as: .duration, in: types) == .duration(.seconds(5_400)))
        #expect(ValueCoercion.read(.string("P2D"), as: .duration, in: types) == .duration(.seconds(172_800)))
        #expect(ValueCoercion.read(.string("PT"), as: .duration, in: types) == nil)
        #expect(ValueCoercion.read(.string("2026-01-01T00:00:00Z"), as: .date, in: types)
            == .date(Date(timeIntervalSince1970: 1_767_225_600)))
        #expect(ValueCoercion.read(.string("yesterday"), as: .date, in: types) == nil)
        #expect(ValueCoercion.read(.null, as: .string, in: types) == nil)
    }
}

/// Words are placed only through a safe set of format specifiers, each argument formatted for the locale.
struct WordsFormatterTests {
    let english = Locale(identifier: "en_US")

    func format(_ format: String, _ arguments: [Value]) -> String? {
        WordsFormatter.format(format, arguments: arguments, locale: english, maximumLength: 100, maximumWidth: 64)
    }

    @Test func argumentsArePlacedInOrderOrByPosition() {
        #expect(format("%@ has %lld items", [.string("Cart"), .integer(3)]) == "Cart has 3 items")
        #expect(format("%2$@ before %1$@", [.string("one"), .string("two")]) == "two before one")
    }

    @Test func numbersMoneyAndDatesAreFormattedForTheLocale() {
        #expect(format("%@", [.integer(12_345)]) == "12,345")
        let price = format("%@", [.money(amount: 499, currencyCode: "USD")])
        #expect(price?.contains("499") == true)
        #expect(price?.contains("$") == true)
    }

    /// A format is refused whatever it's given when a specifier reads memory (`%n`, `%s`), takes its width from an
    /// argument, names a position past the arguments, places any character (`%c`), or has a length modifier String
    /// Catalogs don't write: `h` and `hh` print a number in 16 or 8 bits, 70,000 as 4,464, and `L` reads a long double.
    @Test(arguments: [
        "%n", "%s", "%*d", "%.*f", "%3$@", "%@ %lld", "%c", "%lc", "%hd", "%hhd", "%hu", "%Lf", "%lhd", "%llld", "%l@"
    ], [Value.string("a"), .integer(1)])
    func unsafeOrMismatchedFormatsAreRefused(format text: String, argument: Value) {
        #expect(format(text, [argument]) == nil)
    }

    @Test func aPluralVariableTakesOnlyAWholeNumber() {
        #expect(WordsFormatter.convert(.integer(5), to: .variable, locale: english) as? Int == 5)
        #expect(WordsFormatter.convert(.number(5), to: .variable, locale: english) as? Int == 5)
        #expect(WordsFormatter.convert(.number(2.5), to: .variable, locale: english) == nil)
    }

    @Test func durationsAreWrittenInTheGivenLocale() {
        let french = WordsFormatter.text(of: .duration(.seconds(3_600)), locale: Locale(identifier: "fr_FR"))
        let inEnglish = WordsFormatter.text(of: .duration(.seconds(3_600)), locale: english)
        #expect(french != nil)
        #expect(french != inEnglish)
    }

    @Test func aPercentSignWithNoArgumentsStaysOne() {
        #expect(format("100%%", []) == "100%")
    }

    @Test func wordsLongerThanTheLimitAreRefused() {
        let words = WordsFormatter.format(
            "%@",
            arguments: [.string("abcdef")],
            locale: english,
            maximumLength: 5,
            maximumWidth: 64
        )
        #expect(words == nil)
    }

    /// A field as wide as the limit is formatted; one wider, or a precision past it, is refused before any text is.
    /// So is one wider than a whole number holds, even with no limit: it's refused, never read wrapped or as a trap.
    @Test func aWidthOrPrecisionPastTheLimitIsRefused() {
        #expect(format("%64lld", [.integer(1)])?.count == 64)
        #expect(format("%65lld", [.integer(1)]) == nil)
        #expect(format("%999999999d", [.integer(1)]) == nil)
        #expect(format("%.64f", [.number(1)]) != nil)
        #expect(format("%.65f", [.number(1)]) == nil)
        #expect(format("%1$65@", [.string("a")]) == nil)
        for unbounded in ["%9999999999999999999d", "%.9999999999999999999f"] {
            let words = WordsFormatter.format(
                unbounded,
                arguments: [.integer(1)],
                locale: english,
                maximumLength: .max,
                maximumWidth: .max
            )
            #expect(words == nil)
        }
    }

    /// The words' length bounds a width or a precision too, whatever the width limit, so an app that raises that limit
    /// can't have a field built that the words could never hold. A field as wide as the words may be long is formatted;
    /// one past it, or a precision past it, is refused before any text is, even `%g`'s, which may print fewer digits.
    @Test(arguments: [
        ("%100d", Value.integer(1), true),
        ("%101d", .integer(1), false),
        ("%.100g", .number(0.5), true),
        ("%.101g", .number(0.5), false)
    ])
    func aWidthOrPrecisionPastTheWordsLengthIsRefusedWhateverTheWidthLimit(
        _ format: String,
        _ argument: Value,
        isFormatted: Bool
    ) {
        let words = WordsFormatter.format(
            format,
            arguments: [argument],
            locale: english,
            maximumLength: 100,
            maximumWidth: .max
        )
        #expect((words != nil) == isFormatted)
    }

    /// The whole numbers each specifier takes, from C's types: `%d` an `int`'s, `%lld` and the other 64-bit ones a
    /// `long long`'s. An unsigned one takes only the numbers from 0 its signed twin holds: Foundation prints a negative
    /// number, and with a locale a `%u` past `Int32.max`, as a wrong large one (`%u` of 3,000,000,000 as
    /// 18,446,744,072,414,584,320).
    static let wholeNumberRanges: [String: ClosedRange<Int>] = [
        "%d": Int(Int32.min)...Int(Int32.max),
        "%i": Int(Int32.min)...Int(Int32.max),
        "%u": 0...Int(Int32.max),
        "%ld": Int.min...Int.max,
        "%lld": Int.min...Int.max,
        "%qd": Int.min...Int.max,
        "%jd": Int.min...Int.max,
        "%zd": Int.min...Int.max,
        "%td": Int.min...Int.max,
        "%lu": 0...Int.max,
        "%llu": 0...Int.max
    ]

    /// Numbers at the edges of 8, 16, 32 and 64 bits, signed and not.
    static let edgeNumbers = [
        Int.min, Int(Int32.min) - 1, Int(Int32.min), -70_000, -300, -1, 0, 1, 255, 300, 70_000,
        Int(Int32.max), Int(Int32.max) + 1, Int(UInt32.max), Int(UInt32.max) + 1, Int.max
    ]

    /// A whole number is printed as the number it is, grouped for the locale, or refused: never cut to fewer bits,
    /// and never a negative number read as a large unsigned one.
    @Test(arguments: wholeNumberRanges.keys.sorted(), edgeNumbers)
    func aWholeNumberIsPrintedAsItIsOrRefused(specifier: String, number: Int) throws {
        let range = try #require(Self.wholeNumberRanges[specifier])
        let expected = range.contains(number) ? number.formatted(.number.locale(english)) : nil
        #expect(format(specifier, [.integer(number)]) == expected)
    }

    /// One argument read by two specifiers is refused unless both read it as the same kind.
    @Test func oneArgumentReadAsTwoKindsIsRefused() {
        #expect(format("%1$d %1$lld", [.integer(1)]) == nil)
        #expect(format("%1$d %1$u", [.integer(1)]) == nil)
        #expect(format("%1$d %1$i", [.integer(1)]) == "1 1")
    }

    /// Text placed by `%@` holds to the content rules: a bidi override can't reorder the words around it.
    @Test func textThatBreaksTheContentRulesIsRefused() {
        #expect(format("Hi %@", [.string("Ada")]) == "Hi Ada")
        #expect(format("Hi %@", [.string("A\u{202E}da")]) == nil)
        #expect(format("Hi %@", [.string("A\u{0}da")]) == nil)
    }
}
