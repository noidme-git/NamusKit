import Foundation
import Testing
@testable import NamusKitLanguage

/// The rules a value written as text is held to, each at its bounds: what a string, an identifier, a currency code and
/// an image's address may hold, and the text forms of decimals, moments and lengths of time.
@Suite struct ContentRulesTests {
    @Test func aStringHoldsNoControlOrDirectionOverrideButKeepsLineFeedsAndMarks() {
        for text in ["Hello", "One\nTwo", "Mark\u{200F}ok", "", "\u{928}\u{92E}\u{938}\u{94D}\u{924}\u{947}"] {
            #expect(ContentRules.isValidString(text), "\(text.debugDescription)")
        }
        let refused = [
            "Tab\there", "Bell\u{7}", "Del\u{7F}", "C1\u{85}", "Hel\u{202E}lo", "Iso\u{2066}late", "Up\u{2069}"
        ]
        for text in refused {
            #expect(!ContentRules.isValidString(text), "\(text.debugDescription)")
        }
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
