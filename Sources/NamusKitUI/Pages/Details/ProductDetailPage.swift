import SwiftUI

/// The states a product's page is shown in: its variants to choose; a sold-out size chosen; delivery checked to a
/// postal code it reaches, and to one it doesn't; no reviews yet; and loading.
enum ProductDetailState: PageState {
    case variants
    case unavailableSize
    case deliverable
    case notDeliverable
    case noReviews
    case loading

    static let gallery = ProductDetailState.variants
}

/// What a person chooses and checks on a product's page: its size and colour, a postal code to deliver to, the photo
/// in view, a rating to read the reviews of, and whether it's saved or in the cart. A value the page keeps; every
/// change a person makes goes through it.
struct ProductDetailChoices: Equatable {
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
    /// What buyers rated the product.
    let ratings: RatingSummary
    /// Buyers' reviews, newest first.
    let reviews: [ReviewSummary]
    /// What the page shows: the product, or placeholders while it loads.
    let phase: ContentPhase
    private var helpful: Set<String> = []

    /// The choices `state` starts with.
    init(_ state: ProductDetailState) {
        var ratings = SampleShop.ratings
        var reviews = SampleShop.reviews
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
            ratings = RatingSummary(average: 0, count: 0)
            reviews = []
        case .loading:
            phase = .loading
        }
        estimate = postalCode.isEmpty ? nil : SampleShop.estimate(for: postalCode)
        self.ratings = ratings
        self.reviews = reviews
        self.phase = phase
    }

    /// The identifiers of the dimensions a person must still choose, in the picker's order.
    var missing: [String] {
        SampleShop.variants.filter { $0.isRequired && variants[$0.id] == nil }.map(\.id)
    }

    /// Whether the options chosen are for sale: sold out where any chosen option is, in stock otherwise.
    var chosenStock: StockStatus {
        for dimension in SampleShop.variants {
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
        SampleShop.variants.first { $0.id == "size" }?.options.firstIndex { $0.id == variants["size"] }
    }

    /// Whether Add to Cart can be tapped: not for a sold-out choice, nor once the product is in the cart.
    var canAdd: Bool {
        chosenStock.isAvailable && !isInCart
    }

    /// The reviews of the rating chosen, or every review.
    var shownReviews: [ReviewSummary] {
        guard let ratingFilter else { return reviews }
        return reviews.filter { $0.rating == ratingFilter }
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
/// declarations an Indian listing must make, and its ratings and reviews, over a bar to add it to the cart.
///
/// It fills the detail template with a ``ProductGallery``, a ``PriceLabel`` that shows the MRP inclusive of taxes and
/// the discount on it, a ``RatingIndicator``, a ``VariantPicker`` that marks a sold-out size and the dimensions still
/// to choose and opens the size chart, a ``DataTable`` in centimetres or inches with the size chosen highlighted, a
/// ``DeliveryCheck``, two ``FactList``s, a ``RatingBreakdown`` that picks the ``ReviewRow``s shown, with a link to
/// every review, and an ``ActionBar`` whose button can't add a sold-out size. Its menu saves the product to the
/// wishlist.
struct ProductDetailPage: View {
    private let product: SampleProduct
    @State private var choices: ProductDetailChoices
    @State private var isShowingSizeChart = false

    /// The page of `product` in `state`: the shop's featured kurta by default.
    init(state: ProductDetailState, product: SampleProduct = SampleShop.featured) {
        self.product = product
        _choices = State(initialValue: ProductDetailChoices(state))
    }

    var body: some View {
        DetailTemplate(phase: choices.phase) {
            Section {
                VariantPicker(
                    SampleShop.variants,
                    selection: $choices.variants,
                    showsMissing: choices.showsMissing
                ) { _ in
                    // Only the size offers a chart, so any dimension's chart is the size chart.
                    isShowingSizeChart = true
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
                FactList(Text(verbatim: "Product details"), facts: SampleShop.details, collapsedCount: 3)
                FactList(Text(verbatim: "Legal information"), facts: SampleShop.declarations(of: product))
            }
            Section {
                ProductReviews(choices: $choices)
            } header: {
                Text(verbatim: "Ratings and reviews")
            }
        } media: {
            ProductGallery(SampleShop.gallery, selection: $choices.photo)
        } header: {
            ProductDetailHeader(product: product)
        } bar: {
            ActionBar(
                primary: BarAction(
                    String(choices.isInCart ? "In Your Cart" : "Add to Cart"),
                    systemImage: "cart.badge.plus",
                    isEnabled: choices.canAdd
                ) {
                    choices.add()
                }
            )
        } menu: {
            Button(
                String(choices.isSaved ? "Remove from Wishlist" : "Save to Wishlist"),
                systemImage: choices.isSaved ? "heart.slash" : "heart"
            ) {
                choices.isSaved.toggle()
            }
        }
        .navigationTitle(Text(verbatim: product.name))
        .sheet(isPresented: $isShowingSizeChart) {
            ProductSizeChart(highlightedRow: choices.sizeChartRow)
                .presentationDetents([.medium, .large])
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

/// The top of a product's page: its name as a heading, its price against its MRP, and its rating.
private struct ProductDetailHeader: View {
    let product: SampleProduct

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
            RatingIndicator(product.ratingSummary)
        }
    }
}

/// A product's ratings and the reviews of the rating chosen, with a link to every review, or a line saying there are
/// none yet.
private struct ProductReviews: View {
    @Binding var choices: ProductDetailChoices

    var body: some View {
        RatingBreakdown(choices.ratings, selection: $choices.ratingFilter)
        if choices.reviews.isEmpty {
            Text(verbatim: "No reviews yet. Bought it? Tell others what you think.")
                .textRole(.secondary)
        } else {
            ForEach(choices.shownReviews) { review in
                ReviewRow(review, isHelpful: $choices[isHelpful: review.id])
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
