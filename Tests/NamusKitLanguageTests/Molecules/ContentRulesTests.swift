import Foundation
import Testing
@testable import NamusKitLanguage

/// The rules a value written as text is held to, each at its bounds: what a string, an identifier, a currency code and
/// an image's address may hold, and the text forms of decimals, moments and lengths of time.
@Suite struct ContentRulesTests {
    /// Scotland's flag: a waving black flag, the tags `gbsct`, and a cancel tag.
    static let subdivisionFlag = "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}"

    @Test(arguments: [
        "Hello", "One\nTwo", "Mark\u{200F}ok", "\u{200F}\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "",
        "\u{928}\u{92E}\u{938}\u{94D}\u{924}\u{947}", "Tab\there", "Windows\r\nline",
        "Family \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", "\u{6A9}\u{200C}\u{647}",
        "Go " + ContentRulesTests.subdivisionFlag + "!",
        "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}",
        // A heart with its emoji presentation selector, then a joiner: two invisibles, the one pair writing needs.
        "\u{1F468}\u{200D}\u{2764}\u{FE0F}\u{200D}\u{1F468}", "1\u{FE0F}\u{20E3}",
        // An ideographic variation sequence: one selector after the ideograph it varies.
        "\u{845B}\u{E0100}"
    ])
    func aStringKeepsWhatWritingNeeds(_ text: String) {
        #expect(ContentRules.isValidString(text))
    }

    @Test(arguments: [
        "Bell\u{7}", "Del\u{7F}", "C1\u{85}", "Hel\u{202E}lo", "Iso\u{2066}late", "Up\u{2069}",
        "Hidden\u{FFF9}note\u{FFFA}shown\u{FFFB}", "Shape\u{206E}digits",
        // Tags that spell "ignore" with no flag to draw: text a person never sees.
        "Hi\u{E0069}\u{E0067}\u{E006E}\u{E006F}\u{E0072}\u{E0065}",
        // The same word behind a black flag: no subdivision's flag, so it draws as a plain flag and hides the word.
        "Hi\u{1F3F4}\u{E0069}\u{E0067}\u{E006E}\u{E006F}\u{E0072}\u{E0065}\u{E007F}",
        // Eight tags, one more than any subdivision's flag holds.
        "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E0061}\u{E0062}\u{E0063}\u{E007F}",
        // A tag below the letters and digits inside a flag, and a flag with no tags.
        "\u{1F3F4}\u{E0067}\u{E0002}\u{E0073}\u{E007F}", "\u{1F3F4}\u{E007F}",
        // A flag's tags with no cancel tag, or the language tag.
        "\u{1F3F4}\u{E0067}\u{E0062}", "\u{E0001}\u{E0065}\u{E006E}",
        // A run of variation selectors, one hidden byte each, and selectors with nothing drawn before them.
        "a\u{E0100}\u{E0100}\u{E0100}", "a\u{FE0F}\u{FE0F}", "\u{FE0F}a", "a \u{FE0F}", "a\u{200D}\u{FE0F}",
        // Invisible characters that carry nothing writing needs.
        "Zero\u{200B}width", "Word\u{2060}joiner", "Bom\u{FEFF}", "Mongolian\u{180E}", "Filler\u{3164}",
        "Half\u{FFA0}filler", "\u{115F}Lead", "Soft\u{AD}hyphen",
        // Joiners and marks in a run, which can spell bits a person never sees.
        "a\u{200D}\u{200C}\u{200D}b", "a\u{200E}\u{200F}\u{200E}b", "a\u{200C}\u{200C}b"
    ])
    func aStringHoldsNoControlDirectionOverrideOrHiddenText(_ text: String) {
        #expect(!ContentRules.isValidString(text))
    }

    @Test func anIdentifierIsOneToTheMostScalarsWithNoSpaceControlOrMark() {
        let longest = String(repeating: "a", count: Limits.standard.contentIdentifierLength)
        for text in ["p-1", "caf\u{E9}", longest] {
            #expect(ContentRules.isValidIdentifier(text), "\(text.debugDescription)")
        }
        for text in ["", "a b", "\u{200E}x", "x\ny", "x\u{202E}y", longest + "a"] {
            #expect(!ContentRules.isValidIdentifier(text), "\(text.debugDescription)")
        }
    }

    @Test func anIdentifiersLengthIsTheOneTheCallerGives() {
        #expect(ContentRules.isValidIdentifier("abcd", maximumLength: 4))
        #expect(!ContentRules.isValidIdentifier("abcde", maximumLength: 4))
        #expect(!ContentRules.isValidIdentifier("a", maximumLength: 0))
    }

    @Test func aCurrencyCodeIsThreeASCIICapitals() {
        #expect(ContentRules.isValidCurrencyCode("INR"))
        for code in ["inr", "US", "EURO", "\u{C9}UR", "IN1", ""] {
            #expect(!ContentRules.isValidCurrencyCode(code), "\(code.debugDescription)")
        }
    }

    @Test func anImageAddressIsASecureURLOnAnImageHostWithNothingToStrip() {
        let hosts: Set<String> = ["img.example"]
        #expect(ContentRules.isValidImageAddress("https://img.example/a.jpg", hosts: hosts))
        let refused = [
            "https://other.example/a.jpg", "http://img.example/a.jpg", "https://user@img.example/a.jpg",
            "https://user:pass@img.example/a.jpg", "https://img.example:8443/a.jpg", "https://img.example/a b.jpg",
            "https://img.example/a\\b.jpg", "https://img.example/a\u{200E}.jpg", "HTTPS://img.example/a.jpg",
            "https://img.example/" + String(repeating: "a", count: 2_048)
        ]
        for address in refused {
            #expect(!ContentRules.isValidImageAddress(address, hosts: hosts), "\(address.prefix(60))")
        }
        #expect(!ContentRules.isValidImageAddress("https://img.example/a.jpg", hosts: []))
    }

    @Test func aDecimalIsAtMostEighteenDigitsAndEightAfterThePoint() throws {
        #expect(ContentRules.decimal(from: "499.00") == Decimal(499))
        #expect(ContentRules.decimal(from: "-0.5") == Decimal(string: "-0.5"))
        #expect(ContentRules.decimal(from: "1.12345678") == Decimal(string: "1.12345678"))
        #expect(ContentRules.decimal(from: "12345678901234567.8") == Decimal(string: "12345678901234567.8"))
        let refused = ["00.5", "1.123456789", "1e3", "1234567890123456789", ".5", "5.", "", "-", "+1", "1,5", "\u{661}"]
        for text in refused {
            #expect(ContentRules.decimal(from: text) == nil, "\(text.debugDescription)")
        }
    }

    @Test func aMomentNeedsAnOffset() {
        let newYear = Date(timeIntervalSince1970: 1_767_225_600)
        #expect(ContentRules.date(from: "2026-01-01T00:00:00Z") == newYear)
        #expect(ContentRules.date(from: "2026-01-01T05:30:00+05:30") == newYear)
        let fraction = ContentRules.date(from: "2026-01-01T00:00:00.250Z")?.timeIntervalSince(newYear)
        #expect(fraction.map { abs($0 - 0.25) < 0.001 } == true)
        let refused = [
            "2026-01-01", "2026-01-01T00:00:00", "2026-01-01T00:00:00.123456789012345678901Z", "yesterday", ""
        ]
        for text in refused {
            #expect(ContentRules.date(from: text) == nil, "\(text.debugDescription)")
        }
    }

    /// A moment is one RFC 3339 names with a four-digit year, in UTC: from the first moment of the year 0000 to the
    /// last of 9999. Text past either end, through a longer year or an offset, names none.
    @Test func aMomentIsFromTheYear0000ToTheYear9999InUTC() {
        #expect(ContentRules.date(from: "0000-01-01T00:00:00Z") == Date(timeIntervalSince1970: -62_167_392_000))
        #expect(ContentRules.date(from: "9999-12-31T23:59:59.999Z") != nil)
        #expect(ContentRules.date(from: "9999-12-31T23:59:59+18:00") != nil)
        let refused = [
            "10000-01-01T00:00:00Z", "99999-12-31T23:59:59Z", "9999-12-31T23:00:00-01:00", "0000-01-01T00:00:00+01:00"
        ]
        for text in refused {
            #expect(ContentRules.date(from: text) == nil, "\(text.debugDescription)")
        }
    }

    @Test func aLengthOfTimeIsDaysOrHoursMinutesAndSecondsInOrder() {
        #expect(ContentRules.duration(from: "PT5M") == .seconds(300))
        #expect(ContentRules.duration(from: "PT1H30M") == .seconds(5_400))
        #expect(ContentRules.duration(from: "P2D") == .seconds(172_800))
        #expect(ContentRules.duration(from: "P1234D") == .seconds(1_234 * 86_400))
        #expect(ContentRules.duration(from: "PT123456S") == .seconds(123_456))
        for text in ["P1DT1H", "PT30M1H", "PT1H1H", "PT1234567S", "PT", "P", "P12345D", "PT1.5S", "pt5m", ""] {
            #expect(ContentRules.duration(from: text) == nil, "\(text.debugDescription)")
        }
    }
}
