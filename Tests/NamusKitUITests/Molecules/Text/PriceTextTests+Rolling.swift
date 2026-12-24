import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// How a price changes: its digits roll to the next amount, up or down as it moves, where the change is animated, and
/// change in place where motion is reduced. The Mac draws no animation off screen, so the choice is checked as the
/// value the price rolls by, and where the kit's sources set it.
extension PriceTextTests {
    /// A price that changed, such as a bid outbid or a total after a quantity changed, jumped from one amount to the
    /// next, even where the app animated the change.
    @Test("A price rolls its digits to the next amount through the theme's motion, and sets no transition of its own")
    func rollsThroughTheOwner() throws {
        #expect(try ContentTransitionSources.changesNumbersThroughTheOwner("Molecules/Text/PriceText.swift"))
    }

    @Test("It rolls by the amount shown, one price's or a range's lowest end, so it rolls up as the amount rises")
    func rollingValue() throws {
        let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
        #expect(PriceFormat.rollingValue(of: Pricing(rupees(100_000))) == 100_000)
        #expect(PriceFormat.rollingValue(of: Pricing(rupees(Decimal(string: "499.5")!))) == 499.5)
        let range = try #require(Pricing(price: rupees(500), highestPrice: rupees(800), period: .month))
        #expect(PriceFormat.rollingValue(of: range) == 500, "a range moves as its lowest end does")
        let higher = PriceFormat.rollingValue(of: Pricing(rupees(Decimal(string: "12500.5")!)))
        #expect(higher > PriceFormat.rollingValue(of: Pricing(rupees(12_500))), "a rise, by its fraction too")
    }

    @Test("Where motion is reduced, a price changes in place: it never rolls")
    func heldStillWhereMotionIsReduced() {
        let value = PriceFormat.rollingValue(of: Pricing(Price(amount: 12_500, currencyCode: "INR")))
        #expect(MotionNumberChange.transition(for: value, motion: .reduced, rolls: true) == .identity)
        #expect(MotionNumberChange.transition(for: value, motion: .standard, rolls: true) == .numericText(value: value))
    }
}
