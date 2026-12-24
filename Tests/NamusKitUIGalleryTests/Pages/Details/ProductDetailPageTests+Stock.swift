import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A product sold out on its page: whatever is chosen, it can't be added, and the header says so under its price.
extension ProductDetailPageTests {
    @Test("A product sold out can't be added, whatever is chosen, and says so under its price")
    func soldOutProduct() {
        var jacket = SampleShop.sellerProduct
        jacket.stock = .outOfStock
        var choices = ProductDetailChoices(.variants, product: jacket)
        #expect(choices.missing.isEmpty, "nothing to choose")
        #expect(choices.chosenStock == .outOfStock)
        #expect(!choices.canAdd)
        choices.add()
        #expect(!choices.isInCart)
        var kurta = SampleShop.featured
        kurta.stock = .outOfStock
        let chosen = ProductDetailChoices(.deliverable, product: kurta)
        #expect(chosen.missing.isEmpty)
        #expect(chosen.chosenStock == .outOfStock, "a size and a colour in stock don't put a product sold out on sale")
        #expect(!chosen.canAdd)
        let header = ProductDetailHeader(
            product: jacket, ratings: jacket.ratingSummary, stock: jacket.stock, now: Self.opened
        )
        #expect(PageChecks.stored(StockStatus.self, in: header.body) == [.outOfStock])
        let forSale = ProductDetailHeader(
            product: SampleShop.featured, ratings: SampleShop.ratings, stock: .inStock, now: Self.opened
        )
        #expect(PageChecks.stored(StockStatus.self, in: forSale.body).isEmpty, "a product for sale says nothing of it")
    }
}
