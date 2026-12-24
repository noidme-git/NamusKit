import NamusKitUI
import SwiftUI

/// The states a store's page is shown in: not followed yet; followed; a store with nothing listed yet; and its reviews
/// tab chosen.
enum StoreState: PageState {
    case notFollowing
    case following
    case empty
    case reviews

    static let gallery = StoreState.notFollowing
}

/// A store's tabs: what it sells, its categories, and what buyers said.
enum StoreSection: String, CaseIterable, Hashable {
    case items
    case categories
    case reviews

    /// The tab's title.
    var title: String {
        rawValue.capitalized
    }
}

/// One of a store's categories: an aisle it sells in, and how many of its items are there.
struct StoreCategory: Identifiable, Equatable {
    /// The aisle.
    let aisle: SampleShop.Aisle
    /// How many of the store's items are in it.
    let count: Int

    /// The aisle's identifier.
    var id: String {
        aisle.id
    }
}

/// What a store's page shows of the store, and what a person does there: whether they follow it, the tab chosen, the
/// category whose items show, and the reviews they marked helpful. A value the page keeps; every change a person
/// makes goes through it.
struct Store: Equatable {
    /// The store's name.
    static let name = "Handloom Store"
    /// How many items each shelf holds.
    static let shelfSize = 4
    /// Its face, on its card.
    static let photo = ImageReference(id: "store-photo")
    /// What buyers rated it, once it has sold anything.
    static let rating = RatingSummary(average: 4.6, count: 312, distribution: [5: 220, 4: 60, 3: 18, 2: 6, 1: 8])
    /// Where it ships from, as its card says.
    static let shipsFrom = Fact(
        id: "ships",
        label: Text(verbatim: "Ships from"),
        value: .shown(Text(verbatim: "Jaipur"))
    )

    /// What the store sells, in the order it listed them, the newest last.
    let products: [SampleProduct]
    /// What buyers rated the store.
    let ratings: RatingSummary
    /// The reviews the page shows.
    let reviews: [ReviewSummary]
    /// Whether the person follows the store.
    private(set) var isFollowing: Bool
    /// How many people follow it.
    private(set) var followers: Int
    /// The category whose items show; nil for every item.
    private(set) var category: SampleShop.Aisle?
    /// The tab chosen.
    var section: StoreSection
    /// The rating whose reviews show; nil for every review.
    var ratingFilter: Int?
    private var helpful: Set<String> = []

    /// The store as `state` shows it.
    init(_ state: StoreState) {
        let isEmpty = state == .empty
        products = isEmpty ? [] : ["p01", "p02", "p03", "p04", "p05", "p15", "p16"].map(SampleShop.product)
        ratings = isEmpty ? RatingSummary(average: 0, count: 0) : Self.rating
        reviews = isEmpty ? [] : SampleShop.reviews
        isFollowing = state == .following
        followers = isEmpty ? 0 : (isFollowing ? 2_481 : 2_480)
        section = state == .reviews ? .reviews : .items
    }

    /// The words of the card's Follow: "Follow", or "Following" once the person does.
    var followTitle: String {
        isFollowing ? "Following" : "Follow"
    }

    /// Its best sellers: the items the most people rated, the most first.
    var bestSellers: [SampleProduct] {
        Array(products.sorted { $0.ratings > $1.ratings }.prefix(Self.shelfSize))
    }

    /// Its newest items, the newest first.
    var newArrivals: [SampleProduct] {
        Array(products.reversed().prefix(Self.shelfSize))
    }

    /// The aisles it sells in, in the shop's order, each with how many of its items are there.
    var categories: [StoreCategory] {
        SampleShop.aisles.compactMap { aisle in
            let count = products.count { aisle.productIDs.contains($0.id) }
            return count > 0 ? StoreCategory(aisle: aisle, count: count) : nil
        }
    }

    /// The items the grid shows: the category chosen's, or every item.
    var shown: [SampleProduct] {
        guard let category else { return products }
        return products.filter { category.productIDs.contains($0.id) }
    }

    /// The reviews the tab shows: those of the rating chosen, or every review.
    var shownReviews: [ReviewSummary] {
        guard let ratingFilter else { return reviews }
        return reviews.filter { $0.rating == ratingFilter }
    }

    /// Follows the store, or stops following it.
    mutating func toggleFollow() {
        isFollowing.toggle()
        followers += isFollowing ? 1 : -1
    }

    /// Shows the items of `aisle`, or every item for nil, on the items tab.
    mutating func choose(_ aisle: SampleShop.Aisle?) {
        category = aisle
        section = .items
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

/// A store's page: who the store is, with Follow, over tabs of its items, its categories and its reviews.
///
/// Its tabs are underlined, ``TabStrip``'s underline style, whose line slides to the tab chosen, and fades there with
/// Reduce Motion. It fills the tabbed template with a ``ProviderCard`` as its header, which folds away as a pane
/// scrolls: the store's face, name and seller verification, its rating, where it ships from and how many follow it, and
/// Follow, the card's one action, which turns to Following. The items tab holds two ``Shelf``s of compact
/// ``ProductCard``s, its best sellers and its newest, then every item in the template's columns; the categories tab
/// lists each aisle it sells in, with how many items, and opens that aisle's items under a ``SectionHeader`` with Show
/// All; the reviews tab holds a ``RatingBreakdown`` and ``ReviewRow``s, their count on its tab. A store with nothing
/// yet says so on each tab with an ``EmptyState``. A card opens the product's page. The page writes nothing of its own:
/// the card writes Follow, the tabs each one chosen, by place.
struct StorePage: View {
    @State private var store: Store
    @State private var opened: String?

    /// The store in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: StoreState) {
        _store = State(initialValue: Store(state))
    }

    var body: some View {
        TabbedTemplate(
            selection: $store.section,
            tabs: StoreSection.allCases,
            style: .underline,
            counts: store.ratings.count > 0 ? [.reviews: store.ratings.count] : [:]
        ) { section in
            Text(verbatim: section.title)
        } pane: { section in
            switch section {
            case .items:
                StoreItems(store: $store) { opened = $0 }
            case .categories:
                StoreCategories(store: $store)
            case .reviews:
                StoreReviews(store: $store)
            }
        } header: {
            ProviderCard(
                Store.name,
                photo: Store.photo,
                verifications: [.seller],
                rating: store.ratings.count > 0 ? store.ratings : nil,
                facts: [
                    Store.shipsFrom,
                    Fact(
                        id: "followers",
                        label: Text(verbatim: "Followers"),
                        value: .shown(Text(store.followers, format: .number))
                    )
                ],
                actions: [
                    MenuAction(
                        id: "follow",
                        Text(verbatim: store.followTitle),
                        systemImage: store.isFollowing ? "checkmark" : "plus"
                    ) {
                        store.toggleFollow()
                    }
                ]
            )
            .foldsOnScroll()
        }
        .navigationTitle(Text(verbatim: Store.name))
        .navigationDestination(item: $opened) { id in
            ProductDetailPage(state: .variants, product: SampleShop.product(id))
        }
    }
}

/// A store's items tab: its best sellers and its newest on shelves, then every item, or a category's, in the template's
/// columns; that it has nothing yet, where it hasn't.
private struct StoreItems: View {
    @Binding var store: Store
    let open: (String) -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if store.products.isEmpty {
            EmptyState(
                Text(verbatim: "No items yet"),
                systemImage: "shippingbox",
                description: Text(verbatim: "This store hasn't listed anything yet.")
            )
        } else {
            VStack(alignment: .leading, spacing: theme.spacing.large) {
                if let category = store.category {
                    SectionHeader(
                        Text(verbatim: category.name),
                        count: store.shown.count,
                        actionTitle: Text(verbatim: "Show All")
                    ) {
                        store.choose(nil)
                    }
                } else {
                    shelf("Best Sellers", store.bestSellers)
                    shelf("New Arrivals", store.newArrivals)
                }
                TemplateGrid {
                    ForEach(store.shown) { product in
                        ProductCard(product.summary, onOpen: { open(product.id) })
                    }
                }
            }
        }
    }

    /// A shelf of `products`, compact, under `title`.
    private func shelf(_ title: String, _ products: [SampleProduct]) -> some View {
        Shelf(Text(verbatim: title), items: products) { product in
            ProductCard(product.summary, onOpen: { open(product.id) })
                .productCardStyle(.compact)
        }
    }
}

/// A store's categories tab: each aisle it sells in, with how many items, which opens that aisle's items; that it has
/// none yet, where it hasn't.
private struct StoreCategories: View {
    @Binding var store: Store

    var body: some View {
        if store.categories.isEmpty {
            EmptyState(
                Text(verbatim: "No categories yet"),
                systemImage: "square.grid.2x2",
                description: Text(verbatim: "Categories show here once the store lists items.")
            )
        } else {
            VStack(spacing: 0) {
                ForEach(store.categories) { category in
                    Button {
                        store.choose(category.aisle)
                    } label: {
                        ListRow(Text(verbatim: category.aisle.name)) {
                            EmptyView()
                        } trailing: {
                            CountText(category.count) { count in
                                Text(verbatim: count == 1 ? "item" : "items")
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A store's reviews tab: what buyers rated it, and their reviews of the rating chosen, or a line saying it has none of
/// that rating; that it has none yet, where it hasn't.
struct StoreReviews: View {
    @Binding var store: Store

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if store.reviews.isEmpty {
            EmptyState(
                Text(verbatim: "No reviews yet"),
                systemImage: "star",
                description: Text(verbatim: "Reviews show here once buyers rate this store.")
            )
        } else {
            VStack(alignment: .leading, spacing: theme.spacing.large) {
                RatingBreakdown(store.ratings, selection: $store.ratingFilter)
                UnreviewedRatingLine(chosen: store.ratingFilter, reviews: store.reviews)
                ForEach(store.shownReviews) { review in
                    ReviewRow(review, isHelpful: $store[isHelpful: review.id])
                }
            }
        }
    }
}

#Preview("Store") {
    PagePreview(.store) { (state: StoreState) in
        StorePage(state: state)
    }
}
