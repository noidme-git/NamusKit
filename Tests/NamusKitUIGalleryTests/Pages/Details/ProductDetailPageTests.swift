import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A product's page: choosing its variants, its size chart, a product sold out, checking delivery to a postal code, its
/// price against its MRP and the declarations the sample makes, one rating for the header and the breakdown, a product
/// other than the featured one, its reviews and reporting one, a failed load, the wishlist, what it writes, and its
/// drawing in both directions.
@MainActor
struct ProductDetailPageTests {
    @Test("Adding to the cart before a size and a colour are chosen shows which are missing, and adds nothing")
    func missingChoices() {
        var choices = ProductDetailChoices(.variants)
        #expect(choices.missing == ["size", "colour"])
        choices.add()
        #expect(choices.showsMissing)
        #expect(!choices.isInCart)
        choices.variants = ["size": "m", "colour": "indigo"]
        #expect(choices.missing.isEmpty)
        choices.add()
        #expect(choices.isInCart)
        #expect(!choices.canAdd, "what's in the cart isn't added twice")
    }

    @Test("A size that's sold out can't be added, and says so")
    func unavailableSize() {
        var choices = ProductDetailChoices(.unavailableSize)
        #expect(choices.chosenStock == .outOfStock)
        #expect(!choices.canAdd)
        choices.add()
        #expect(!choices.isInCart)
        choices.variants["size"] = "l"
        #expect(choices.canAdd)
    }

    @Test("A postal code is six digits, the first not a zero")
    func postalCodes() {
        #expect(SampleShop.isPostalCode("560034"))
        #expect(!SampleShop.isPostalCode("56003"))
        #expect(!SampleShop.isPostalCode("060034"))
        #expect(!SampleShop.isPostalCode("56003a"))
    }

    @Test("Checking a postal code shows whether it's delivered to, and when it arrives where it is")
    func delivery() throws {
        var choices = ProductDetailChoices(.variants)
        #expect(choices.delivery == nil)
        choices.check("560034")
        let deliverable = try #require(DeliveryCheckLook.estimate(of: choices.delivery, for: "560034"))
        #expect(deliverable.isDeliverable)
        #expect(deliverable.arrival != nil)
        choices.check("110001")
        #expect(DeliveryCheckLook.estimate(of: choices.delivery, for: "110001")?.isDeliverable == false)
        #expect(ProductDetailChoices(.deliverable).delivery?.estimate.isDeliverable == true)
        #expect(ProductDetailChoices(.notDeliverable).delivery?.estimate.isDeliverable == false)
    }

    @Test("The header shows the price against the MRP, captioned, inclusive of all taxes; the sample's declarations")
    func price() {
        let product = SampleShop.featured
        #expect(product.mrp > product.price)
        let header = ProductDetailHeader(
            product: product, ratings: product.ratingSummary, stock: product.stock, now: Self.opened
        )
        let words = WebsiteGallery.shownWords(in: header.body)
        #expect(words.contains("MRP"), "the MRP's caption")
        #expect(words.contains("Inclusive of all taxes"), "the price's caption")
        let facts = Set(SampleShop.declarations(of: product).map(\.id))
        #expect(facts == ["mrp", "netQuantity", "unitPrice", "origin", "maker", "customerCare"])
    }

    @Test(
        "The header and the breakdown show the same summary of the ratings in each state",
        arguments: [ProductDetailState.variants, .unavailableSize, .deliverable, .notDeliverable, .noReviews]
    )
    func oneRating(state: ProductDetailState) {
        let ratings = ProductDetailChoices(state).ratings
        let applied = AppliedAccessibilityReading.values(
            in: ProductDetailPage(state: state).frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
        )
        let shown = applied.count { $0 == RatingIndicatorLook.accessibility(ratings) }
        #expect(shown == 2, "the header's, then the breakdown's")
        if state == .noReviews {
            #expect(!applied.contains(RatingIndicatorLook.accessibility(SampleShop.featured.ratingSummary)))
        }
    }

    @Test("A product opened from the grid shows its own rating, and none of the featured product's ratings")
    func gridProductsRating() {
        let bottle = SampleShop.product("p07")
        let applied = AppliedAccessibilityReading.values(
            in: ProductDetailPage(state: .variants, product: bottle)
                .frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
        )
        #expect(applied.contains(RatingIndicatorLook.accessibility(bottle.ratingSummary)))
        #expect(!applied.contains(RatingIndicatorLook.accessibility(SampleShop.ratings)))
    }

    @Test("A product other than the featured one shows its own photo, prices and rating, and none of the kurta's")
    func otherProduct() {
        let bottle = SampleShop.product("p07")
        let choices = ProductDetailChoices(.variants, product: bottle)
        #expect(choices.listing.gallery.map(\.id) == ["p07"])
        #expect(choices.listing.variants.isEmpty, "no sizes or colours")
        #expect(choices.listing.details.isEmpty)
        #expect(choices.listing.declarations.map(\.id) == ["mrp", "unitPrice", "customerCare"])
        #expect(choices.ratings == bottle.ratingSummary)
        #expect(choices.listing.reviews.isEmpty)
        #expect(!choices.listing.showsReviews, "no breakdown of counts it doesn't have")
        #expect(choices.missing.isEmpty)
        #expect(choices.canAdd)
        let kurta = ProductDetailChoices(.variants)
        #expect(kurta.listing.showsReviews)
        #expect(kurta.ratings == SampleShop.ratings)
    }

    @Test(
        "Before the product loads there's nothing to add: Add to Cart is neither tappable nor on the page",
        arguments: [(ProductDetailState.variants, true), (.failed, false), (.loading, false)]
    )
    func addOnceLoaded(state: ProductDetailState, adds: Bool) {
        var choices = ProductDetailChoices(state)
        #expect(choices.canAdd == adds)
        choices.variants = ["size": "m", "colour": "indigo"]
        choices.add()
        #expect(choices.isInCart == adds)
        let words = WebsiteGallery.shownWords(in: ProductDetailPage(state: state).body)
        #expect(words.contains("Add to Cart") == adds)
    }

    @Test("The size chart has a row for each size the picker offers, its chest and length in centimetres and in inches")
    func sizeChartRows() throws {
        let sizes = try #require(SampleShop.variants.first { $0.id == "size" }).options.map(\.id)
        #expect(SampleShop.sizeChartUnits.map(\.id) == ["cm", "in"])
        for unit in SampleShop.SizeChartUnit.allCases {
            let rows = SampleShop.sizeChart(in: unit)
            #expect(rows.map(\.id) == sizes, "\(unit)")
            #expect(rows.allSatisfy { $0.cells.count == SampleShop.sizeChartColumns.count - 1 }, "\(unit)")
            #expect(SampleShop.sizeChartMeasurements(in: unit).map(\.id) == sizes, "\(unit)")
        }
        let format = SampleShop.sizeChartFormat.locale(Locale(identifier: "en_US"))
        func written(_ unit: SampleShop.SizeChartUnit) -> [String]? {
            SampleShop.sizeChartMeasurements(in: unit).first { $0.id == "m" }?.measurements.map(format.format)
        }
        #expect(written(.centimetres) == ["102 cm", "107 cm"], "size M's chest and length")
        #expect(written(.inches) == ["40 in", "42 in"])
    }

    @Test("The size chart highlights the size chosen, sold out or not, and none before one is chosen", arguments: [
        (ProductDetailState.variants, nil),
        (.deliverable, 1),
        (.unavailableSize, 3)
    ] as [(ProductDetailState, Int?)])
    func sizeChartHighlight(state: ProductDetailState, row: Int?) {
        #expect(ProductDetailChoices(state).sizeChartRow == row)
    }

    @Test("The size chart draws inside a phone's screen, left to right and right to left")
    func sizeChartDraws() throws {
        try PhoneScreen.expectDraws(ProductSizeChart(highlightedRow: 1))
    }

    @Test("Three reviews show, of the rating chosen or of every rating; a product with none shows none")
    func reviews() {
        var choices = ProductDetailChoices(.variants)
        #expect(choices.shownReviews.map(\.id) == SampleShop.reviews.map(\.id))
        for stars in 1...5 {
            choices.ratingFilter = stars
            #expect(!choices.shownReviews.isEmpty, "\(stars) stars")
            #expect(choices.shownReviews.count <= ProductDetailChoices.reviewsShown)
            #expect(choices.shownReviews.allSatisfy { $0.rating == stars })
            #expect(UnreviewedRatingLine.stars(chosen: stars, in: choices.listing.reviews) == nil)
        }
        let none = ProductDetailChoices(.noReviews)
        #expect(none.shownReviews.isEmpty)
        #expect(none.ratings.isEmpty)
        #expect(none.listing.showsReviews, "the breakdown says there are no ratings yet")
    }

    @Test("A rating chosen that no review has says so; one with reviews shows them")
    func unreviewedRating() {
        var listing = SampleShop.listing(of: SampleShop.featured)
        listing.reviews = listing.reviews.filter { $0.rating == 5 }
        var choices = ProductDetailChoices(.variants, listing: listing)
        #expect(UnreviewedRatingLine.stars(chosen: nil, in: listing.reviews) == nil, "nothing chosen")
        choices.ratingFilter = 3
        #expect(choices.shownReviews.isEmpty)
        #expect(UnreviewedRatingLine.stars(chosen: 3, in: listing.reviews) == 3)
        choices.ratingFilter = 5
        #expect(UnreviewedRatingLine.stars(chosen: 5, in: listing.reviews) == nil)
        #expect(!choices.shownReviews.isEmpty)
        #expect(UnreviewedRatingLine.stars(chosen: 3, in: []) == nil, "with no reviews at all, the page says that")
    }

    /// The breakdown offered no way to write a review, under a line that invited one where there were none yet.
    @Test("The breakdown offers to write a review, with reviews or none yet", arguments: [
        ProductDetailState.variants, .noReviews
    ])
    func write(state: ProductDetailState) {
        let reviews = ProductReviews(choices: .constant(ProductDetailChoices(state)), reporting: .constant(nil)) {}
        #expect(PageChecks.holds("onWrite", in: reviews.body))
    }

    @Test("A review reported says so where it shows")
    func report() throws {
        var choices = ProductDetailChoices(.variants)
        let first = try #require(choices.shownReviews.first)
        #expect(!first.isReported)
        choices.report(first.id)
        #expect(choices.shownReviews.first?.isReported == true)
        #expect(choices.shownReviews.dropFirst().allSatisfy { !$0.isReported })
    }

    @Test("A failed load can be tried again, and shows the product once it loads")
    func reload() {
        var choices = ProductDetailChoices(.failed)
        #expect(choices.phase == .failed)
        choices.reload()
        #expect(choices.phase == .loaded)
        var loaded = ProductDetailChoices(.variants)
        loaded.reload()
        #expect(loaded == ProductDetailChoices(.variants), "a page that loaded has nothing to try again")
    }

    @Test("The wishlist is a toggle in the kit's symbol style, which writes each tap")
    func wishlist() {
        #expect(Self.holds(SymbolToggleStyle.self, in: ProductDetailPage(state: .variants).body))
    }

    @Test("A review marked helpful stays marked until it's marked again")
    func helpful() {
        var choices = ProductDetailChoices(.variants)
        let first = SampleShop.reviews[0].id
        choices[isHelpful: first] = true
        #expect(choices[isHelpful: first])
        choices[isHelpful: first] = false
        #expect(!choices[isHelpful: first])
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries the shop's words", arguments: [
        (ProductDetailState.variants, "appeared phase=loaded"),
        (.unavailableSize, "appeared phase=loaded"),
        (.deliverable, "appeared phase=loaded"),
        (.notDeliverable, "appeared phase=loaded"),
        (.noReviews, "appeared phase=loaded"),
        (.outOfStock, "appeared phase=loaded"),
        (.comingSoon, "appeared phase=loaded"),
        (.deal, "appeared phase=loaded"),
        (.loading, "appeared phase=loading"),
        (.failed, "appeared phase=failed")
    ])
    func states(state: ProductDetailState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { ProductDetailPage(state: state) })
        let written = PageChecks.written(entries, in: DetailTemplateEvents.category)
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords + [Store.name])
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ProductDetailState.allCases
    )
    func draws(state: ProductDetailState) throws {
        try PhoneScreen.expectDraws(ProductDetailPage(state: state))
    }

    @Test("The page is drawn in its template's frame, a container for VoiceOver")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ProductDetailPage(state: .variants).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }

    /// Whether `value`, a view's value, holds a `T` among its stored values; never through a class, whose references
    /// can loop.
    private static func holds<T>(_ type: T.Type, in value: Any, depth: Int = 0) -> Bool {
        guard depth < 64 else { return false }
        if value is T {
            return true
        }
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle != .class else { return false }
        return mirror.children.contains { holds(type, in: $0.value, depth: depth + 1) }
    }
}
