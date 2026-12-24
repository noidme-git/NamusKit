import NamusKitCore
import NamusKitUI
import SwiftUI

/// The states the product grid is shown in: results; loading; paid placements at the top; some products sold out;
/// filters that match nothing; a failure; and offline, with the results it last had.
enum ProductGridState: PageState {
    case results
    case loading
    case sponsored
    case outOfStock
    case noResults
    case failed
    case offline

    static let gallery = ProductGridState.results
}

/// What the product grid shows: the shop's products, filtered, sorted and shown a page at a time, and which are saved
/// or in the cart. A value the page keeps; every change a person makes goes through it.
struct ProductGridResults: Equatable {
    /// How many cards show at first, and how many more each time the end of the grid comes into view.
    static let pageSize = 12

    /// What the results are doing: showing, loading, failed, or offline since a moment.
    private enum Load: Equatable {
        case live
        case loading
        case failed
        case offline(since: Date)
    }

    private var load: Load
    private let products: [SampleProduct]
    private var saved: Set<String> = []
    private var inCart: Set<String> = []
    private(set) var shownCount = Self.pageSize

    /// The filters chosen. A change starts the grid again from its first page.
    var selection = FilterSelection() {
        didSet { shownCount = Self.pageSize }
    }
    /// The order chosen, a ``SampleSort``'s raw value, as the sort menu holds it. A change starts the grid again.
    var sort = SampleSort.relevance.rawValue {
        didSet { shownCount = Self.pageSize }
    }

    /// The results as `state` shows them.
    init(_ state: ProductGridState) {
        var products = SampleShop.products
        var selection = FilterSelection()
        var load = Load.live
        switch state {
        case .results:
            break
        case .loading:
            load = .loading
        case .sponsored:
            for index in [2, 12] {
                products[index].isSponsored = true
            }
        case .outOfStock:
            for index in [1, 4, 12] {
                products[index].stock = .outOfStock
            }
            products[6].stock = .limited(remaining: 2)
        case .noResults:
            // No product is rated five stars.
            selection.set(.minimumRating(5), for: SampleShop.ratingFacet)
        case .failed:
            load = .failed
        case .offline:
            load = .offline(since: SampleShop.moment)
        }
        self.products = products
        self.selection = selection
        self.load = load
    }

    /// The products the filters let through, in the order chosen.
    var matches: [SampleProduct] {
        SampleShop.sorted(
            products.filter { SampleShop.matches($0, selection) },
            by: SampleSort(rawValue: sort) ?? .relevance
        )
    }

    /// The products the grid shows so far.
    var shown: [SampleProduct] {
        Array(matches.prefix(shownCount))
    }

    /// Whether there are more to show when the end comes into view.
    var hasMore: Bool {
        shownCount < matches.count
    }

    /// What the grid shows: placeholders, the cards, the empty content, the failure, or the cards it last had.
    var phase: ContentPhase {
        switch load {
        case .loading: .loading
        case .failed: .failed
        case .offline(let since): .offline(lastUpdated: since)
        case .live: matches.isEmpty ? .empty : .loaded
        }
    }

    /// How many products `selection` would let through: what the filter sheet's button says before it's applied.
    func count(matching selection: FilterSelection) -> Int {
        products.count { SampleShop.matches($0, selection) }
    }

    /// Shows the next page of cards.
    mutating func loadMore() {
        shownCount = min(shownCount + Self.pageSize, matches.count)
    }

    /// Clears every filter.
    mutating func clearFilters() {
        selection = FilterSelection()
    }

    /// Loads the results again, from the first page: after a failure, or a pull to refresh.
    mutating func reload() {
        load = .live
        shownCount = Self.pageSize
    }

    /// Whether the product with the identifier `id` is saved: a binding for its card's heart.
    subscript(isSaved id: String) -> Bool {
        get { saved.contains(id) }
        set {
            if newValue {
                saved.insert(id)
            } else {
                saved.remove(id)
            }
        }
    }

    /// Adds the product with the identifier `id` to the cart.
    mutating func add(_ id: String) {
        inCart.insert(id)
    }

    /// Whether the product with the identifier `id` is in the cart.
    func isInCart(_ id: String) -> Bool {
        inCart.contains(id)
    }
}

/// The shop's grid of products: a search's or a category's results, as cards in as many columns as fit and one at
/// the largest text sizes, under a bar of filters and a sort menu.
///
/// It fills the grid template with ``ProductCard``s, a ``FilterBar`` with a ``SortMenu``, a count of results, and an
/// ``EmptyState`` for no results and for a failure; the filters open in a ``FilterSheet`` that shows how many results
/// they'd give before they're applied. Paid placements are marked as such on their cards, and a tap on the mark says
/// why they're there; sold-out products show as sold out, never hidden. A card opens the product's page. The empty
/// grid's Clear Filters, the page's own button, writes itself as a page entry; the components write the rest.
struct ProductGridPage: View {
    @State private var results: ProductGridResults
    @State private var draft = FilterSelection()
    @State private var isFiltering = false
    @State private var isExplainingSponsored = false
    @State private var opened: String?

    @EnvironmentLog private var log

    /// The grid in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: ProductGridState) {
        _results = State(initialValue: ProductGridResults(state))
    }

    /// What the empty grid's Clear Filters does: writes it to `events`, with how many filters applied, then clears
    /// every one.
    static func clearFilters(_ results: inout ProductGridResults, events: PageEvents) {
        events.filtersCleared(count: results.selection.appliedCount)
        results.clearFilters()
    }

    var body: some View {
        GridTemplate(phase: results.phase, refresh: reload, loadMore: nextPage) {
            ForEach(results.shown) { product in
                ProductCard(
                    product.summary,
                    isSaved: $results[isSaved: product.id],
                    isInCart: results.isInCart(product.id),
                    onAdd: { results.add(product.id) },
                    onExplainSponsored: { isExplainingSponsored = true },
                    onOpen: { opened = product.id }
                )
            }
        } filters: {
            FilterBar(selection: $results.selection, facets: SampleShop.facets, onShowFilters: showFilters) {
                SortMenu(options: SampleShop.sortOptions, selection: $results.sort)
            }
        } header: {
            CountText(results.matches.count) { count in
                Text(verbatim: count == 1 ? "product" : "products")
            }
            .textRole(.secondary)
        } empty: {
            EmptyState(
                Text(verbatim: "No products match"),
                systemImage: "magnifyingglass",
                description: Text(verbatim: "Try fewer filters, or a wider price range.")
            ) {
                Button(String("Clear Filters")) {
                    Self.clearFilters(&results, events: PageEvents(log: log))
                }
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load the products"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                results.reload()
            }
        }
        .navigationTitle(Text(verbatim: "Home and clothing"))
        .sheet(isPresented: $isFiltering) {
            FilterSheet(SampleShop.facets, selection: $draft, resultCount: results.count(matching: draft)) {
                results.selection = draft
                isFiltering = false
            }
        }
        .alert(String("Sponsored"), isPresented: $isExplainingSponsored) {
            Button(String("OK")) {}
        } message: {
            Text(verbatim: "Sellers pay to show these products here. They're picked for what you're looking at.")
        }
        .navigationDestination(item: $opened) { id in
            ProductDetailPage(state: .variants, product: SampleShop.product(id))
        }
    }

    /// Loads the results again from the first page, as a pull to refresh asks.
    private func reload() {
        results.reload()
    }

    /// What reaching the end of the grid does: shows the next page of results while there's one.
    private var nextPage: (@MainActor () async -> Void)? {
        guard results.hasMore else { return nil }
        return { results.loadMore() }
    }

    /// Opens the filter sheet on a copy of the filters chosen, applied only when the person asks.
    private func showFilters() {
        draft = results.selection
        isFiltering = true
    }
}

#Preview("Product grid") {
    PagePreview(.productGrid) { (state: ProductGridState) in
        ProductGridPage(state: state)
    }
}
