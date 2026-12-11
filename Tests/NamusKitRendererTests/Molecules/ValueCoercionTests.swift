import Foundation
import NamusKitLanguage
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
        #expect(ValueCoercion.coerce(.decimal(large), to: .integer, in: types) == .integer(9_007_199_254_740_993))
        let tooLarge = try #require(Decimal(string: "92233720368547758080"))
        #expect(ValueCoercion.coerce(.decimal(tooLarge), to: .integer, in: types) == nil)
        #expect(ValueCoercion.wholeNumber(of: Decimal(-12)) == -12)
    }

    @Test func textMustBeCleanAndIdentifiersPlain() {
        #expect(ValueCoercion.coerce(.string("Hello"), to: .string, in: types) == .string("Hello"))
        #expect(ValueCoercion.coerce(.string("One\nTwo"), to: .string, in: types) == .string("One\nTwo"))
        #expect(ValueCoercion.coerce(.string("One\tTwo"), to: .string, in: types) == .string("One\tTwo"))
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
        WordsFormatter.format(format, arguments: arguments, locale: english, maximumLength: 100)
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

    @Test(arguments: ["%n", "%s", "%*d", "%.*f", "%3$@", "%@ %lld", "%c", "%lc"])
    func unsafeOrMismatchedFormatsAreRefused(format text: String) {
        #expect(format(text, [.string("a")]) == nil)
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
        let words = WordsFormatter.format("%@", arguments: [.string("abcdef")], locale: english, maximumLength: 5)
        #expect(words == nil)
    }
}
