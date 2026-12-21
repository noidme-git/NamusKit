import SwiftUI

/// The states a product's page is shown in: its variants to choose; a sold-out size chosen; delivery checked to a
/// postal code it reaches, and to one it doesn't; no reviews yet; loading; and a load that failed.
enum ProductDetailState: PageState {
    case variants
    case unavailableSize
    case deliverable
    case notDeliverable
    case noReviews
    case loading
    case failed

    static let gallery = ProductDetailState.variants
}

/// What a person chooses and checks on a product's page, and what the page shows of the product: its size and
/// colour, a postal code to deliver to, the photo in view, a rating to read the reviews of, the reviews marked helpful
/// or reported, and whether it's saved or in the cart. A value the page keeps; every change a person makes goes
/// through it.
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
    /// When the product reaches the postal code checked, or that it doesn't; nil before a check.
    private(set) var estimate: DeliveryEstimate?
    /// Whether the product is in the cart.
    private(set) var isInCart = false
    /// What the page shows of the product: its photos, options, details, declarations, ratings and reviews.
    let listing: SampleListing
    /// What the page shows: the product, placeholders while it loads, or a failure to try again.
    private(set) var phase: ContentPhase
    private var helpful: Set<String> = []
    private var reported: Set<String> = []

    /// The choices `state` starts with on the page of `product`: the shop's featured kurta by default.
    init(_ state: ProductDetailState, product: SampleProduct = SampleShop.featured) {
        self.init(state, listing: SampleShop.listing(of: product))
    }

    /// The choices `state` starts with on a page that shows `listing`; with no reviews yet, it shows no ratings and
    /// no reviews.
    init(_ state: ProductDetailState, listing: SampleListing) {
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
        case .loading:
            phase = .loading
        case .failed:
            phase = .failed
        }
        estimate = postalCode.isEmpty ? nil : SampleShop.estimate(for: postalCode)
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

    /// Whether the options chosen are for sale: sold out where any chosen option is, in stock otherwise.
    var chosenStock: StockStatus {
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

    /// The star level chosen where the product has reviews but none of that level, for the page to say so; nil
    /// otherwise.
    var unreviewedRating: Int? {
        guard let ratingFilter, !listing.reviews.isEmpty, shownReviews.isEmpty else { return nil }
        return ratingFilter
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
        estimate = SampleShop.estimate(for: code)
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

/// A product's page: its photos, name, price and rating, its sizes and colours, a delivery check, its details and the
/// declarations the sample makes about it, and its ratings and reviews, over a bar to add it to the cart.
///
/// It fills the detail template with a ``ProductGallery``, a ``PriceLabel`` that shows the MRP inclusive of taxes and
/// the discount on it, a ``RatingIndicator``, a ``VariantPicker`` that marks a sold-out size and the dimensions still
/// to choose and opens the size chart, a ``DataTable`` in centimetres or inches with the size chosen highlighted, a
/// ``DeliveryCheck``, two ``FactList``s, a ``RatingBreakdown`` that picks the ``ReviewRow``s shown and offers to write
/// one, with a link to every review and a ``ReportForm`` behind each review's Report, and an ``ActionBar`` whose button
/// can't add a sold-out size. The header's rating and the breakdown show the same summary. A product other than the
/// featured one shows only what the sample knows of it. Its menu's heart, a toggle in ``SymbolToggleStyle``, saves the
/// product to the wishlist; a load that failed shows an ``EmptyState`` that tries again.
struct ProductDetailPage: View {
    private let product: SampleProduct
    @State private var choices: ProductDetailChoices
    @State private var isShowingSizeChart = false
    @State private var reporting: ReviewReport?
    @State private var isWriting = false

    /// The page of `product` in `state`: the shop's featured kurta by default. The state and the product set the page
    /// up once, as it opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: ProductDetailState, product: SampleProduct = SampleShop.featured) {
        self.product = product
        _choices = State(initialValue: ProductDetailChoices(state, product: product))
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
            Section {
                DeliveryCheck(
                    postalCode: $choices.postalCode,
                    estimate: choices.estimate,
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
        } media: {
            ProductGallery(choices.listing.gallery, selection: $choices.photo)
        } header: {
            ProductDetailHeader(product: product, ratings: choices.ratings)
        } bar: {
            // Until the product loads there's nothing to add, so no bar to add it with.
            if choices.showsProduct {
                ActionBar(
                    primary: BarAction(
                        String(choices.isInCart ? "In Your Cart" : "Add to Cart"),
                        systemImage: "cart.badge.plus",
                        isEnabled: choices.canAdd
                    ) {
                        choices.add()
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
        .sheet(item: $reporting) { report in
            ReviewReportSheet { _ in
                choices.report(report.id)
            }
        }
        .sheet(isPresented: $isWriting) {
            ReviewsPage.writing
        }
    }
}

/// The featured product's size chart, in a sheet of its own: the garment's chest and length in each size, in
/// centimetres or inches, with the size chosen highlighted, sold out or not.
struct ProductSizeChart: View {
    /// The row of the size chosen; nil before one is chosen.
    let highlightedRow: Int?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var unit = SampleShop.SizeChartUnit.centimetres.rawValue

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: theme.spacing.medium) {
                    DataTable(
                        columns: SampleShop.sizeChartColumns,
                        rows: SampleShop.sizeChart(in: SampleShop.SizeChartUnit(rawValue: unit) ?? .centimetres),
                        highlightedRow: highlightedRow,
                        units: SampleShop.sizeChartUnits,
                        unit: $unit
                    )
                    Text(verbatim: "Measured flat across the garment, not on the body.")
                        .textRole(.secondary)
                }
                .padding(theme.spacing.medium)
            }
            .navigationTitle(Text(verbatim: "Size chart"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String("Close")) {
                        dismiss()
                    }
                }
            }
        }
    }
}

/// The top of a product's page: its name as a heading, its price against its MRP, inclusive of all taxes, and its
/// rating, the same summary the page's breakdown shows.
struct ProductDetailHeader: View {
    let product: SampleProduct
    let ratings: RatingSummary

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            Text(verbatim: product.name)
                .textRole(.title)
                .viewAccessibility(ViewAccessibility(traits: .isHeader))
            PriceLabel(
                SampleShop.rupees(product.price),
                original: product.mrp > product.price ? SampleShop.rupees(product.mrp) : nil,
                originalCaption: Text(verbatim: "MRP"),
                caption: Text(verbatim: "Inclusive of all taxes"),
                emphasis: .prominent
            )
            RatingIndicator(ratings)
        }
    }
}

/// A product's ratings, with a way to write a review, and the reviews of the rating chosen, each with a way to report
/// it, with a link to every review; a line saying a rating chosen has no reviews, or that there are none yet.
struct ProductReviews: View {
    @Binding var choices: ProductDetailChoices
    @Binding var reporting: ReviewReport?
    let write: () -> Void

    var body: some View {
        RatingBreakdown(choices.ratings, selection: $choices.ratingFilter, onWrite: write)
        if choices.listing.reviews.isEmpty {
            Text(verbatim: "No reviews yet. Bought it? Tell others what you think.")
                .textRole(.secondary)
        } else {
            if let stars = choices.unreviewedRating {
                Text(verbatim: "No \(stars)-star reviews yet")
                    .textRole(.secondary)
            }
            ForEach(choices.shownReviews) { review in
                ReviewRow(review, isHelpful: $choices[isHelpful: review.id]) {
                    reporting = ReviewReport(id: review.id)
                }
            }
            NavigationLink {
                ReviewsPage(state: .reviews)
            } label: {
                Text(verbatim: "See All Reviews")
            }
            .buttonStyle(TextButtonStyle())
        }
    }
}

#Preview("Product detail") {
    PagePreview(.productDetail) { (state: ProductDetailState) in
        ProductDetailPage(state: state)
    }
}
