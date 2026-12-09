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
        (-3, .compact, 0)
    ])
    func nounCount(count: Int, notation: CountText.Notation, given: Int) {
        var counts: [Int] = []
        let noun = { (count: Int) -> Text in
            counts.append(count)
            return Text(verbatim: "ratings")
        }
        _ = CountText.shown(count, noun: noun, notation: notation, isParenthesized: false)
        _ = CountText.spoken(count, noun: noun)
        #expect(counts == [given, given])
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
