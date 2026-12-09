import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct BadgeTests {
    /// A count, the largest the badge shows, and what it shows.
    struct CountCase {
        var count: Int
        var maximum = 99
        var shown: BadgeCount
    }

    @Test("A count badge shows nothing, the count, or the maximum with a plus sign", arguments: [
        CountCase(count: 0, shown: .hidden),
        CountCase(count: -3, shown: .hidden),
        CountCase(count: 1, shown: .exact(1)),
        CountCase(count: 99, shown: .exact(99)),
        CountCase(count: 100, shown: .overflow(maximum: 99)),
        CountCase(count: 12_345, shown: .overflow(maximum: 99)),
        CountCase(count: 9, maximum: 9, shown: .exact(9)),
        CountCase(count: 10, maximum: 9, shown: .overflow(maximum: 9)),
        CountCase(count: Int.max, maximum: 999, shown: .overflow(maximum: 999))
    ])
    func counts(of testCase: CountCase) {
        #expect(BadgeCount(count: testCase.count, maximum: testCase.maximum) == testCase.shown)
    }

    @Test("A discount badge shows whole percents, rounded down, from 1% to 100%", arguments: [
        ("0.5", 50),
        ("0.339", 33),
        ("0.01", 1),
        ("1", 100),
        ("0.009", nil),
        ("0", nil),
        ("1.5", nil),
        ("-0.2", nil)
    ])
    func discountPercent(fraction: String, percent: Int?) throws {
        let fraction: Decimal = try #require(Decimal(string: fraction))
        #expect(Badge.discountPercent(fraction) == percent)
    }

    @Test("A discount badge for no fraction shows nothing")
    func noDiscount() {
        #expect(Badge.discountPercent(nil) == nil)
    }

    @Test("A discount written as a floating-point literal shows the percent it was written as")
    func floatingPointDiscount() {
        #expect(Badge.discountPercent(0.57) == 57)
        #expect(Badge.discountPercent(0.29) == 29)
    }

    @Test("A discount badge shows the discount a price's fraction gives")
    func discountFromPrices() {
        let price = Price(amount: 499, currencyCode: "INR")
        #expect(Badge.discountPercent(price.discountFraction(from: Price(amount: 999, currencyCode: "INR"))) == 50)
        #expect(Badge.discountPercent(price.discountFraction(from: Price(amount: 500, currencyCode: "INR"))) == nil)
    }

    @Test("A maximum below 1 is treated as 1")
    func smallMaximum() {
        #expect(BadgeCount(count: 1, maximum: 0) == .exact(1))
        #expect(BadgeCount(count: 2, maximum: -5) == .overflow(maximum: 1))
    }

    @Test("VoiceOver reads a symbol badge's name, and skips one without a name, whose row says what it means")
    @MainActor
    func symbolReading() {
        let named = Badge.symbolReading(name: Text(verbatim: "Mentioned"))
        #expect(named == AccessibilityReading(label: .given(Text(verbatim: "Mentioned"))))
        #expect(Badge.symbolReading(name: nil) == .hidden)
    }
}
