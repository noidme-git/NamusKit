import NamusKitUI
import SwiftUI

/// The states a product's page is shown in: its variants to choose; a sold-out size chosen; delivery checked to a
/// postal code it reaches, and to one it doesn't; no reviews yet; the product sold out, and coming soon, each with
/// Notify Me; a live deal; loading; and a load that failed.
enum ProductDetailState: PageState {
    case variants
    case unavailableSize
    case deliverable
    case notDeliverable
    case noReviews
    case outOfStock
    case comingSoon
    case deal
    case loading
    case failed

    static let gallery = ProductDetailState.variants
}

/// What a person chooses and checks on a product's page, and what the page shows of the product: its size and
/// colour, a postal code to deliver to, the photo in view, a rating to read the reviews of, the reviews and questions
/// marked helpful, the reviews reported, whether it's saved or in the cart, and whether the person asked to be told
/// when it's for sale. A value the page keeps; every change a person makes goes through it.
struct ProductDetailChoices: Equatable {
    /// How many reviews the page shows, of the rating chosen or of every rating; the rest are a link away.
    static let reviewsShown = 3

    /// The option chosen in each of the product's dimensions, by the dimension's identifier.
    var variants: [String: String] = [:]
    /// The postal code typed in the delivery check.
    var postalCode = ""
    /// The photo in view, by its place in the gallery.
    var photo = 0
    /// The rating whose reviews show; nil for every review.
    var ratingFilter: Int?
    /// Whether the product is saved to the wishlist.
    var isSaved = false
    /// Whether the variant picker marks the dimensions still to choose: after a try to add the product without them.
    private(set) var showsMissing = false
    /// The shop's answer for the postal code checked: when the product reaches it, or that it doesn't; nil before a
    /// check.
    private(set) var delivery: DeliveryCheck.Answer?
    /// Whether the product is in the cart.
    private(set) var isInCart = false
    /// Whether the person asked to be told once the product, sold out or coming soon, is for sale.
    var isNotified = false
    /// When the product's live deal ends, fixed as the page opens; nil without a deal.
    let dealEnd: Date?
    /// What the page shows of the product: its photos, options, details, declarations, ratings and reviews.
    let listing: SampleListing
    /// Whether the product itself is for sale, whatever is chosen.
    let stock: StockStatus
    /// What the page shows: the product, placeholders while it loads, or a failure to try again.
    private(set) var phase: ContentPhase
    private var helpful: Set<String> = []
    private var reported: Set<String> = []

    /// The choices `state` starts with on the page of `product`, opened at `now`, for sale as far as the product's own
    /// stock says, unless the state sells it out or makes it coming soon: the shop's featured kurta by default.
    init(_ state: ProductDetailState, product: SampleProduct = SampleShop.featured, now: Date = .now) {
        self.init(state, listing: SampleShop.listing(of: product), stock: product.stock, now: now)
    }

    /// The choices `state` starts with on a page that shows `listing`, opened at `now`, of a product whose own stock is
    /// `stock`, unless the state sells it out or makes it coming soon; with no reviews yet, it shows no ratings and no
    /// reviews.
    init(_ state: ProductDetailState, listing: SampleListing, stock: StockStatus = .inStock, now: Date = .now) {
        self.stock = state.stock(openedAt: now) ?? stock
        dealEnd = state.dealEnd(openedAt: now)
        var listing = listing
        var phase = ContentPhase.loaded
        switch state {
        case .variants:
            break
        case .unavailableSize:
            variants = ["size": "xl", "colour": "indigo"]
        case .deliverable:
            variants = ["size": "m", "colour": "indigo"]
            postalCode = "560034"
        case .notDeliverable:
            variants = ["size": "m", "colour": "indigo"]
            postalCode = "110001"
        case .noReviews:
            listing.ratings = RatingSummary(average: 0, count: 0)
            listing.reviews = []
        case .outOfStock, .comingSoon, .deal:
            break
        case .loading:
            phase = .loading
        case .failed:
            phase = .failed
        }
        delivery = postalCode.isEmpty ? nil : Self.delivery(to: postalCode)
        self.listing = listing
        self.phase = phase
    }

    /// What buyers rated the product: the one summary the page's header and its breakdown both show.
    var ratings: RatingSummary {
        listing.ratings
    }

    /// The identifiers of the dimensions a person must still choose, in the picker's order.
    var missing: [String] {
        listing.variants.filter { $0.isRequired && variants[$0.id] == nil }.map(\.id)
    }

    /// Whether the product, in the options chosen, is for sale: as its own stock says where the product itself isn't,
    /// whatever is chosen; sold out where any chosen option is; in stock otherwise.
    var chosenStock: StockStatus {
        guard stock.isAvailable else { return stock }
        for dimension in listing.variants {
            guard let id = variants[dimension.id], let option = dimension.options.first(where: { $0.id == id }) else {
                continue
            }
            if !option.stock.isAvailable {
                return option.stock
            }
        }
        return .inStock
    }

    /// The size chart's row of the size chosen, sold out or not, for the chart to highlight; nil before one is chosen.
    var sizeChartRow: Int? {
        listing.variants.first { $0.id == "size" }?.options.firstIndex { $0.id == variants["size"] }
    }

    /// Whether the product shows: loaded, not loading or failed. Until then there's nothing to add.
    var showsProduct: Bool {
        switch phase {
        case .loaded, .offline: true
        case .loading, .empty, .failed: false
        }
    }

    /// Whether Add to Cart can be tapped: once the product shows, not for a sold-out choice, nor once the product is
    /// in the cart.
    var canAdd: Bool {
        showsProduct && chosenStock.isAvailable && !isInCart
    }

    /// The reviews the page shows: the first ``reviewsShown`` of the rating chosen, or of every rating, each saying
    /// whether the person reported it.
    var shownReviews: [ReviewSummary] {
        let matching = listing.reviews.filter { review in ratingFilter.map { review.rating == $0 } ?? true }
        return matching.prefix(Self.reviewsShown).map { review in
            var review = review
            review.isReported = reported.contains(review.id)
            return review
        }
    }

    /// Adds the product to the cart, or, while a dimension is still to choose, marks which.
    mutating func add() {
        guard canAdd else { return }
        guard missing.isEmpty else {
            showsMissing = true
            return
        }
        isInCart = true
    }

    /// Checks delivery to `code`.
    mutating func check(_ code: String) {
        postalCode = code
        delivery = Self.delivery(to: code)
    }

    /// The shop's answer for `code`: when the product reaches it, or that it doesn't.
    private static func delivery(to code: String) -> DeliveryCheck.Answer {
        DeliveryCheck.Answer(postalCode: code, estimate: SampleShop.estimate(for: code))
    }

    /// Tries a failed load again, which in the sample gets the product; a page that loaded has nothing to try again.
    mutating func reload() {
        guard phase == .failed else { return }
        phase = .loaded
    }

    /// Marks the review with the identifier `id` as reported by the person, once the report is sent.
    mutating func report(_ id: String) {
        reported.insert(id)
    }

    /// Whether the review with the identifier `id` is marked helpful: a binding for its row.
    subscript(isHelpful id: String) -> Bool {
        get { helpful.contains(id) }
        set {
            if newValue {
                helpful.insert(id)
            } else {
                helpful.remove(id)
            }
        }
    }
}

/// A product's page: its photos and its buy box, its sizes and colours, the store that sells it, the shop's offers, a
/// delivery check, its details and the declarations the sample makes about it, its ratings and reviews, buyers'
/// questions, and products like it, over a bar to add it to the cart. A product sold out or coming soon says so under
/// its price and offers Notify Me in place of Add to Cart; a sold-out size can't be added.
///
/// It fills the detail template with a ``ProductGallery``; a buy box of a ``PriceLabel`` that shows the MRP inclusive
/// of taxes and the discount on it, in the deal's tone during a live deal, with a ``Countdown`` to the deal's real end,
/// a ``StockStatusText``, a ``RatingIndicator`` and the page's own buy button; a ``VariantPicker`` that marks a
/// sold-out size and the dimensions still to choose and opens the size chart, a ``DataTable`` in centimetres or inches
/// with the size chosen highlighted; a ``ProviderCard`` for the store, with Visit Store; a ``Shelf`` of
/// ``PromotionTile``s; a ``DeliveryCheck``, two ``FactList``s, a ``RatingBreakdown`` that picks the ``ReviewRow``s
/// shown and offers to write one, with a link to every review and a ``ReportForm`` behind each review's Report;
/// ``QuestionAnswerRow``s; a ``Shelf`` of compact ``ProductCard``s; and an ``ActionBar`` with the store before the buy
/// button, held back until the buy box has scrolled away. The header's rating and the breakdown show the same summary.
/// A product other than the featured one shows only what the sample knows of it. Its menu's heart, a toggle in
/// ``SymbolToggleStyle``, saves the product to the wishlist; a load that failed shows an ``EmptyState`` that tries
/// again.
struct ProductDetailPage: View {
    private let product: SampleProduct
    @State private var choices: ProductDetailChoices
    @State private var isShowingSizeChart = false
    @State private var reporting: ReviewReport?
    @State private var isWriting = false
    @State private var isShowingOffers = false
    @State private var isVisitingStore = false
    @State private var opened: String?

    /// The page of `product` in `state`, opened at `now`: the shop's featured kurta by default. The state and the
    /// product set the page up once, as it opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: ProductDetailState, product: SampleProduct = SampleShop.featured, now: Date = .now) {
        self.product = product
        _choices = State(initialValue: ProductDetailChoices(state, product: product, now: now))
    }

    var body: some View {
        DetailTemplate(phase: choices.phase) {
            if !choices.listing.variants.isEmpty {
                Section {
                    VariantPicker(
                        choices.listing.variants,
                        selection: $choices.variants,
                        showsMissing: choices.showsMissing
                    ) { _ in
                        // Only the size offers a chart, so any dimension's chart is the size chart.
                        isShowingSizeChart = true
                    }
                }
            }
            if choices.showsProduct {
                Section {
                    ProductStore { isVisitingStore = true }
                } header: {
                    Text(verbatim: "Sold by")
                }
                Section {
                    ProductOffers { isShowingOffers = true }
                }
            }
            Section {
                DeliveryCheck(
                    postalCode: $choices.postalCode,
                    answer: choices.delivery,
                    isValid: SampleShop.isPostalCode
                ) { code in
                    choices.check(code)
                }
            } header: {
                Text(verbatim: "Delivery")
            }
            Section {
                if !choices.listing.details.isEmpty {
                    FactList(Text(verbatim: "Product details"), facts: choices.listing.details, collapsedCount: 3)
                }
                FactList(Text(verbatim: "Legal information"), facts: choices.listing.declarations)
            }
            if choices.listing.showsReviews {
                Section {
                    ProductReviews(choices: $choices, reporting: $reporting) {
                        isWriting = true
                    }
                } header: {
                    Text(verbatim: "Ratings and reviews")
                }
            }
            if !SampleShop.questions(of: product).isEmpty {
                Section {
                    ProductQuestions(questions: SampleShop.questions(of: product), choices: $choices)
                } header: {
                    Text(verbatim: "Questions and answers")
                }
            }
            if choices.showsProduct, !SampleShop.similar(to: product).isEmpty {
                Section {
                    ProductSimilar(products: SampleShop.similar(to: product)) { opened = $0 }
                }
            }
        } media: {
            ProductGallery(choices.listing.gallery, selection: $choices.photo)
        } header: {
            ProductBuyBox(product: product, choices: $choices)
        } bar: {
            // Until the product loads there's nothing to add, so no bar to add it with.
            if choices.showsProduct {
                ActionBar(
                    leading: [BarAction(String("Visit Store"), systemImage: "storefront") { isVisitingStore = true }],
                    primary: BarAction(
                        choices.buyTitle,
                        systemImage: choices.buySymbol,
                        isEnabled: choices.canBuy
                    ) {
                        choices.buy()
                    }
                )
            }
        } menu: {
            Toggle(isOn: $choices.isSaved) {
                Text(verbatim: "Save to Wishlist")
            }
            .toggleStyle(.symbol("heart", tone: .danger))
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load this product"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                choices.reload()
            }
        }
        .navigationTitle(Text(verbatim: product.name))
        .sheet(isPresented: $isShowingSizeChart) {
            ProductSizeChart(highlightedRow: choices.sizeChartRow)
                .presentationDetents([.medium, .large])
        }
        .reportSheet(
            item: $reporting,
            title: ReviewReport.title,
            question: ReviewReport.question,
            reasons: ReviewReport.reasons
        ) { review, _, _ in
            choices.report(review.id)
        }
        .sheet(isPresented: $isWriting) {
            ReviewsPage.writing
        }
        .sheet(isPresented: $isShowingOffers) {
            StandInSheet(
                title: "Offers",
                heading: "Every offer on this product",
                systemImage: "tag",
                message: "The shop lists each offer here, with its terms and the code to use it."
            )
        }
        .navigationDestination(isPresented: $isVisitingStore) {
            StorePage(state: .notFollowing)
        }
        .navigationDestination(item: $opened) { id in
            ProductDetailPage(state: .variants, product: SampleShop.product(id))
        }
    }
}

#Preview("Product detail") {
    PagePreview(.productDetail) { (state: ProductDetailState) in
        ProductDetailPage(state: state)
    }
}
