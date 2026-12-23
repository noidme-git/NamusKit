import Foundation
import Testing
@testable import NamusKitUI

/// How something is priced: one price or a range, once or per period, with a range's ends in order and in one
/// currency.
struct PricingTests {
    /// `amount` rupees.
    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    @Test("A range keeps its ends lowest first, whichever order they come in")
    func ordersTheEnds() throws {
        let given = try #require(Pricing(price: Self.rupees(800), highestPrice: Self.rupees(500)))
        #expect(given.price == Self.rupees(500))
        #expect(given.highestPrice == Self.rupees(800))
        let rent = try #require(Pricing(price: Self.rupees(500), highestPrice: Self.rupees(800), period: .month))
        #expect(rent.price == Self.rupees(500))
        #expect(rent.highestPrice == Self.rupees(800))
        #expect(rent.period == .month)
        #expect(given == Pricing(price: Self.rupees(500), highestPrice: Self.rupees(800)), "one value either way")
    }

    /// `Decimal(19.99)` is 19.98999999999999488: compared raw, a "range" from it to 19.99 showed as "₹19.99 – ₹19.99".
    @Test("Ends the kit's views show alike are one price, even where one came through a Double")
    func equalEndsAreOnePrice() throws {
        let same = try #require(Pricing(price: Self.rupees(500), highestPrice: Self.rupees(500), period: .day))
        #expect(same.price == Self.rupees(500))
        #expect(same.highestPrice == nil)
        #expect(same.period == .day)
        let exact = Self.rupees(try #require(Decimal(string: "19.99")))
        let settled = try #require(Pricing(price: exact, highestPrice: Self.rupees(Decimal(19.99))))
        #expect(settled.price == exact)
        #expect(settled.highestPrice == nil)
    }

    @Test("Two prices in different currencies make no pricing; one currency written in lower case is the same")
    func refusesMixedCurrencies() {
        #expect(Pricing(price: Self.rupees(500), highestPrice: Price(amount: 10, currencyCode: "USD")) == nil)
        let lowerCase = Pricing(price: Self.rupees(500), highestPrice: Price(amount: 800, currencyCode: "inr"))
        #expect(lowerCase?.highestPrice == Self.rupees(800))
    }

    @Test("Only one price paid once is single; a range or a price per period isn't")
    func single() throws {
        #expect(Pricing(Self.rupees(499)).single == Self.rupees(499))
        #expect(Pricing(amount: 499, currencyCode: "INR").single == Self.rupees(499))
        #expect(try #require(Pricing(price: Self.rupees(499))).single == Self.rupees(499))
        #expect(Pricing(amount: 15_000, currencyCode: "INR", period: .month).single == nil)
        #expect(try #require(Pricing(price: Self.rupees(500), highestPrice: Self.rupees(800))).single == nil)
    }

    @Test("One price made from an amount has that amount, its currency in upper case, and its period")
    func oneAmount() {
        let rent = Pricing(amount: 15_000, currencyCode: "inr", period: .month)
        #expect(rent.price == Self.rupees(15_000))
        #expect(rent.highestPrice == nil)
        #expect(rent.period == .month)
        #expect(Pricing(Self.rupees(499)).period == nil, "paid once")
    }

    @Test("A price is paid per hour, day, week, month or year")
    func periods() {
        #expect(Pricing.Period.allCases == [.hour, .day, .week, .month, .year])
    }
}
