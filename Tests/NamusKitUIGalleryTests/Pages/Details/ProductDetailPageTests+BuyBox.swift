import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A product's buy box and what follows it: Notify Me for a product sold out or coming soon, a live deal's countdown to
/// its real end and its tone until then, the bar held back behind the box and led by the store, the store that sells
/// it, the shop's offers, the product's questions, and products like it.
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
        func header(stock: StockStatus, dealEnd: Date? = nil) -> ProductDetailHeader {
            ProductDetailHeader(
                product: SampleShop.featured,
                ratings: SampleShop.ratings,
                stock: stock,
                dealEnd: dealEnd,
                now: Self.opened
            )
        }
        let soon = header(stock: .comingSoon(on: nil))
        #expect(PageChecks.stored(StockStatus.self, in: soon.body) == [.comingSoon(on: nil)])
        let deal = header(stock: .inStock, dealEnd: Self.opened.addingTimeInterval(3_600))
        #expect(PageChecks.stored(Countdown.self, in: deal.body).count == 1)
        #expect(PageChecks.stored(Countdown.self, in: header(stock: .inStock).body).isEmpty)
    }

    /// Once the deal's countdown said it ended, the price kept the deal's tone.
    @Test("A live deal's price is in the deal's tone until the deal ends; every other price in the regular tone",
          arguments: ProductDetailState.allCases)
    func priceTone(state: ProductDetailState) {
        let choices = ProductDetailChoices(state, now: Self.opened)
        func tones(at date: Date) -> [PriceTone] {
            let header = ProductDetailHeader(
                product: SampleShop.featured,
                ratings: choices.ratings,
                stock: choices.stock,
                dealEnd: choices.dealEnd,
                now: date
            )
            return PageChecks.stored(PriceTone.self, in: header.body)
        }
        #expect(tones(at: Self.opened) == [state == .deal ? .deal : .regular])
        if let end = choices.dealEnd {
            #expect(tones(at: end.addingTimeInterval(-1)) == [.deal])
            #expect(tones(at: end) == [.regular], "the deal ended")
            // The box draws its header again as the deal ends.
            #expect(choices.schedule.entries(from: Self.opened, mode: .normal) == [Self.opened, end])
        }
        let box = ProductBuyBox(product: SampleShop.featured, choices: .constant(choices))
        #expect(PageChecks.stored(MomentsSchedule.self, in: box.body) == [choices.schedule])
    }

    @Test("The buy box holds the bar back until it scrolls away, and the bar has Visit Store before the buy button",
          arguments: [ProductDetailState.variants, .outOfStock, .deal])
    func buyBoxAndBar(state: ProductDetailState) {
        let choices = ProductDetailChoices(state, now: Self.opened)
        let box = ProductBuyBox(product: SampleShop.featured, choices: .constant(choices))
        #expect(PageChecks.stored(TemplateBarMarker.self, in: box.body).count == 1)
        let page = ProductDetailPage(state: state, now: Self.opened)
        let actions = PageChecks.stored(BarAction.self, in: page.body).map { WebsiteGallery.shownWords(in: $0.title) }
        #expect(actions == [["Visit Store"], [choices.buyTitle]], "the store leads; the buy button is the bar's own")
    }

    /// VoiceOver heard "Notified, button": no state, and nothing said that a second tap stops asking.
    @Test("VoiceOver hears the buy box's Notify Me as a toggle, on once asked; Add to Cart as a plain button")
    func notifyReading() {
        func toggles(_ choices: ProductDetailChoices) -> [ViewAccessibility] {
            let box = ProductBuyBox(product: SampleShop.featured, choices: .constant(choices))
            return AppliedAccessibilityReading.values(in: box.frame(width: PhoneScreen.width))
                .filter { $0.traits.contains(.isToggle) }
        }
        var soldOut = ProductDetailChoices(.outOfStock, now: Self.opened)
        #expect(toggles(soldOut) == [.toggle(isOn: false)])
        soldOut.buy()
        #expect(toggles(soldOut) == [.toggle(isOn: true)])
        #expect(toggles(ProductDetailChoices(.deliverable, now: Self.opened)).isEmpty)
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
