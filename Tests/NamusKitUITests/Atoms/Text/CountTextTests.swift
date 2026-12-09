import Foundation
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
}
