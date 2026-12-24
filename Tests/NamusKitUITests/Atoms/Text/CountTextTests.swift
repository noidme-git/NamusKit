import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct CountTextTests {
    static let india = Locale(identifier: "en_IN")
    static let unitedStates = Locale(identifier: "en_US")

    @Test("An exact count shows every digit, grouped as the locale groups them", arguments: [
        (1_204, unitedStates, "1,204"),
        (120_000, india, "1,20,000"),
        (7, unitedStates, "7")
    ])
    func exact(count: Int, locale: Locale, shown: String) {
        #expect(count.formatted(CountFormat.style(for: .exact).locale(locale)) == shown)
    }

    @Test("A short count rounds towards zero, so it never shows more than there are", arguments: [
        (1_204, unitedStates, "1.2K"),
        (1_999, unitedStates, "1.9K"),
        (999, unitedStates, "999"),
        (1_250_000, unitedStates, "1.2M"),
        (1_200_000, india, "12L"),
        (15_000_000, india, "1.5Cr"),
        (0, unitedStates, "0")
    ])
    func compact(count: Int, locale: Locale, shown: String) {
        #expect(count.formatted(CountFormat.style(for: .compact).locale(locale)) == shown)
    }

    /// The figures are the short forms the locale's own rules write, cut towards zero: 1,999 is at least 1.9K, never
    /// 2K, which would claim more than there are.
    @Test("An at-least count writes its number in the short form, rounded towards zero", arguments: [
        (50, india, "50"),
        (1_000, india, "1K"),
        (1_999, unitedStates, "1.9K"),
        (1_00_000, india, "1L"),
        (1_99_999, india, "1.9L"),
        (2_50_00_000, india, "2.5Cr")
    ])
    func atLeastNumber(count: Int, locale: Locale, shown: String) {
        #expect(count.formatted(CountFormat.style(for: .atLeast).locale(locale)) == shown)
    }

    @Test("A count below zero shows as zero", arguments: [(-3, 0), (0, 0), (5, 5), (Int.max, Int.max)])
    func belowZero(count: Int, shown: Int) {
        #expect(CountFormat.shown(count) == shown)
    }

    /// A noun given as one `Text` could agree with the count only if the app picked its form itself, and in the short
    /// form it never saw the number.
    @MainActor
    @Test("The noun is given the exact count to take its form from, in both notations and for VoiceOver", arguments: [
        (1_999, CountText.Notation.compact, 1_999),
        (1, .exact, 1),
        (1_204, .exact, 1_204),
        (-3, .compact, 0),
        (1_000, .atLeast, 1_000)
    ])
    func nounCount(count: Int, notation: CountText.Notation, given: Int) {
        var counts: [Int] = []
        let noun = { (count: Int) -> Text in
            counts.append(count)
            return Text(verbatim: "ratings")
        }
        _ = CountText.shown(count, noun: noun, notation: notation, isParenthesized: false)
        _ = CountText.spoken(count, notation: notation, noun: noun)
        #expect(counts == [given, given])
    }
}

/// The at-least form, as it's drawn: the words are resolved as SwiftUI resolves them for India's English (see
/// `Text.spokenWords`), so the sign comes from the kit's String Catalog, as it does on screen.
@MainActor
struct CountTextAtLeastTests {
    @Test("An at-least count shows its short form and a sign that there are more", arguments: [
        (50, "50+"),
        (999, "999+"),
        (1_000, "1K+"),
        (1_999, "1.9K+"),
        (1_00_000, "1L+"),
        (1_00_00_000, "1Cr+")
    ])
    func shown(count: Int, shown: String) {
        #expect(CountText.shown(count, noun: nil, notation: .atLeast, isParenthesized: false).spokenWords == shown)
    }

    @Test("The sign stays with the number, inside the parentheses and before the app's noun")
    func shownWithNounAndParentheses() {
        let noun = { (_: Int) -> Text in Text(verbatim: "bought") }
        let counted = CountText.shown(1_000, noun: noun, notation: .atLeast, isParenthesized: false)
        let parenthesized = CountText.shown(1_000, noun: nil, notation: .atLeast, isParenthesized: true)
        #expect(counted.spokenWords == "1K+ bought")
        #expect(parenthesized.spokenWords == "(1K+)")
    }

    @Test("VoiceOver reads every digit of the lower bound and that there may be more, never the sign")
    func reading() {
        let noun = { (_: Int) -> Text in Text(verbatim: "ratings") }
        let thousand = CountText.accessibility(1_000, notation: .atLeast, noun: nil)
        let lakh = CountText.accessibility(1_00_000, notation: .atLeast, noun: nil)
        let counted = CountText.accessibility(1_000, notation: .atLeast, noun: noun)
        #expect(thousand.spokenGivenLabel == "1,000 or more")
        #expect(lakh.spokenGivenLabel == "1,00,000 or more")
        #expect(counted.spokenGivenLabel == "1,000 or more ratings")
        // The other notations still read the exact count alone.
        #expect(CountText.accessibility(1_999, notation: .compact, noun: nil).englishLabel == "1,999")
    }
}

@MainActor
struct CountTextAccessibilityTests {
    @Test("VoiceOver reads every digit of a count and its noun, never the compact form or the parentheses")
    func reading() {
        #expect(CountText.accessibility(1_204, noun: nil).englishLabel == "1,204")
        #expect(CountText.accessibility(1_999) { _ in Text(verbatim: "ratings") }.spokenGivenLabel == "1,999 ratings")
        #expect(CountText.accessibility(-3, noun: nil).englishLabel == "0")
    }
}
