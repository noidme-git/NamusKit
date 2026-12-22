import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A product's buy box and what follows it: Notify Me for a product sold out or coming soon, a live deal's countdown to
/// its real end, the store that sells it, the shop's offers, the product's questions, and products like it.
extension ProductDetailPageTests {
    /// A fixed moment the pages open at, so each end is the same in every run.
    static let opened = Date(timeIntervalSince1970: 1_766_400_000)

    @Test("A product sold out or coming soon offers Notify Me for Add to Cart, which turns to Notified and back",
          arguments: [ProductDetailState.outOfStock, .comingSoon])
    func notify(state: ProductDetailState) {
        var choices = ProductDetailChoices(state, now: Self.opened)
        #expect(!choices.stock.isAvailable)
        #expect(choices.offersNotify)
        #expect(choices.buyTitle == "Notify Me")
        #expect(choices.canBuy)
        choices.buy()
        #expect(choices.isNotified)
        #expect(!choices.isInCart, "asking to be told adds nothing to the cart")
        #expect(choices.buyTitle == "Notified")
        choices.buy()
        #expect(!choices.isNotified)
    }

    @Test("A product for sale offers Add to Cart; a sold-out size can't be added and offers no Notify Me")
    func addToCart() {
        var choices = ProductDetailChoices(.deliverable, now: Self.opened)
        #expect(!choices.offersNotify)
        #expect(choices.buyTitle == "Add to Cart")
        #expect(choices.canBuy)
        choices.buy()
        #expect(choices.isInCart)
        #expect(choices.buyTitle == "In Your Cart")
        #expect(!choices.canBuy)
        let size = ProductDetailChoices(.unavailableSize, now: Self.opened)
        #expect(!size.offersNotify)
        #expect(!size.canBuy)
    }

    @Test("Coming soon says the day it comes, after the page opened")
    func comingSoon() throws {
        let choices = ProductDetailChoices(.comingSoon, now: Self.opened)
        guard case .comingSoon(let day) = choices.stock else {
            Issue.record("coming soon, not \(choices.stock)")
            return
        }
        #expect(try #require(day) > Self.opened)
    }

    @Test("A live deal counts down to its real end, fixed as the page opens; no other state has a deal")
    func deal() throws {
        let choices = ProductDetailChoices(.deal, now: Self.opened)
        #expect(try #require(choices.dealEnd) > Self.opened)
        #expect(ProductDetailChoices(.deal, now: Self.opened).dealEnd == choices.dealEnd, "the end never moves")
        for state in ProductDetailState.allCases where state != .deal {
            #expect(ProductDetailChoices(state, now: Self.opened).dealEnd == nil)
        }
    }

    @Test("The header shows the stock it's given and a deal's countdown only during a deal")
    func header() {
        let product = SampleShop.featured
        let soon = ProductDetailHeader(product: product, ratings: SampleShop.ratings, stock: .comingSoon(on: nil))
        #expect(PageChecks.stored(StockStatus.self, in: soon.body) == [.comingSoon(on: nil)])
        let end = Self.opened.addingTimeInterval(3_600)
        let deal = ProductDetailHeader(product: product, ratings: SampleShop.ratings, stock: .inStock, dealEnd: end)
        #expect(PageChecks.stored(Countdown.self, in: deal.body).count == 1)
        let plain = ProductDetailHeader(product: product, ratings: SampleShop.ratings, stock: .inStock)
        #expect(PageChecks.stored(Countdown.self, in: plain.body).isEmpty)
    }

    @Test("Products like it come from its own aisle, never the product itself")
    func similar() {
        let product = SampleShop.featured
        let similar = SampleShop.similar(to: product)
        #expect(!similar.isEmpty)
        #expect(!similar.contains { $0.id == product.id })
        let aisle = SampleShop.aisle(of: product.id)
        #expect(similar.allSatisfy { aisle?.productIDs.contains($0.id) == true })
    }

    @Test("The featured product has two answered questions; a product the sample knows less of has none")
    func questions() {
        #expect(SampleShop.questions(of: SampleShop.featured).count == 2)
        #expect(SampleShop.questions(of: SampleShop.sellerProduct).isEmpty)
    }

    @Test("A question marked helpful stays marked until it's marked again")
    func helpfulQuestion() throws {
        var choices = ProductDetailChoices(.variants, now: Self.opened)
        let question = try #require(SampleShop.questions(of: SampleShop.featured).first)
        choices[isHelpful: question.id] = true
        #expect(choices[isHelpful: question.id])
        choices[isHelpful: question.id] = false
        #expect(!choices[isHelpful: question.id])
    }
}
