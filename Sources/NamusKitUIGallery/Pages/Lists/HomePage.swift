import NamusKitUI
import SwiftUI

/// The states the home is shown in: signed in, with what's made for the person; signed out, asked to sign in; with no
/// address to deliver to yet; a quick shop, whose cards count what's in the cart; loading; offline, with what it last
/// had; and a load that failed.
enum HomeState: PageState {
    case signedIn
    case signedOut
    case locationNotSet
    case quickCommerce
    case loading
    case offline
    case failed

    static let gallery = HomeState.signedIn
}

/// A part of the home above its grid, each a module of the grid template, in the order they show.
enum HomeModule: Hashable, Identifiable {
    /// The shop's offers, in a carousel that moves on by itself.
    case hero
    /// A banner that asks a person who isn't signed in to sign in.
    case signIn
    /// A shelf of the products the person viewed.
    case keepShopping
    /// A shelf of the shop's aisles.
    case aisles
    /// A shelf of the shop's offers.
    case offers
    /// A shelf of the products the person bought before.
    case buyAgain

    var id: Self {
        self
    }
}

/// What the home shows: whether the person is signed in, where things go, its modules, the tab chosen, and the
/// products picked for them a page at a time, with which are saved and in the cart. A value the page keeps; every
/// change a person makes goes through it.
struct HomeFeed: Equatable {
    /// How many cards show at first, and how many more each time the end of the grid comes into view.
    static let pageSize = 12
    /// How long each of the hero's offers shows before the next comes by itself.
    static let heroInterval = Duration.seconds(5)
    /// The products the person bought before, the latest first.
    static let boughtBefore = ["p06", "p08", "p20", "p21"]
    /// The quick shop's cart: how many of each product it holds.
    static let quickCart = ["p07": 2, "p08": 1]

    /// What the products are doing: showing, loading, failed, or offline since a moment.
    private enum Load: Equatable {
        case live
        case loading
        case failed
        case offline(since: Date)
    }

    private var load: Load
    /// Whether the person is signed in: only then does the home show what's made for them.
    let isSignedIn: Bool
    /// Whether the shop delivers in minutes: its cards count what's in the cart, with a stepper.
    let isQuick: Bool
    /// The postal code a person typed while signed out; nil once they're signed in.
    private let typedCode: String?
    private var saved: Set<String> = []
    private var cart: [String: Int] = [:]
    private(set) var shownCount = HomeFeed.pageSize

    /// The person's address things go to; nil where none is chosen yet.
    var addressID: PostalAddress.ID?
    /// The tab chosen: one of the shop's aisles, or nil for All. A change starts the grid again from its first page.
    var tab: SampleShop.Aisle? {
        didSet { shownCount = Self.pageSize }
    }

    /// The home as `state` shows it.
    init(_ state: HomeState) {
        load = switch state {
        case .loading: .loading
        case .failed: .failed
        case .offline: .offline(since: SampleShop.moment)
        default: .live
        }
        isSignedIn = state != .signedOut
        isQuick = state == .quickCommerce
        let home = SampleShop.addresses[0]
        addressID = state == .signedOut || state == .locationNotSet ? nil : home.id
        typedCode = state == .signedOut ? home.postalCode : nil
        cart = isQuick ? Self.quickCart : [:]
        tab = nil
    }

    /// The modules above the grid, in order: what's made for the person only while they're signed in, and the request
    /// to sign in while they're not.
    var modules: [HomeModule] {
        isSignedIn ? [.hero, .keepShopping, .aisles, .offers, .buyAgain] : [.hero, .signIn, .aisles, .offers]
    }

    /// What the location line says: where things go, how soon in a quick shop, or a request for an address.
    var placeTitle: String {
        if let address = SampleShop.addresses.first(where: { $0.id == addressID }) {
            let place = "\(address.recipientName), \(address.postalCode)"
            return isQuick ? "Delivery in 12 minutes to \(place)" : "Deliver to \(place)"
        }
        if let typedCode {
            return "Deliver to \(typedCode)"
        }
        return "Add a delivery address"
    }

    /// What the location line knows of the place: set, or not set yet.
    var placeStatus: LocationLine.Status {
        addressID == nil && typedCode == nil ? .notSet : .set
    }

    /// Its tabs: All, then each of the shop's aisles.
    var tabs: [SampleShop.Aisle?] {
        [nil] + SampleShop.aisles
    }

    /// The products of the tab chosen, in the shop's order.
    var picks: [SampleProduct] {
        tab?.products ?? SampleShop.products
    }

    /// The products the grid shows so far.
    var shown: [SampleProduct] {
        Array(picks.prefix(shownCount))
    }

    /// Whether there are more to show when the end comes into view.
    var hasMore: Bool {
        shownCount < picks.count
    }

    /// What the grid shows: placeholders, the cards, the failure, or the cards it last had.
    var phase: ContentPhase {
        switch load {
        case .live: .loaded
        case .loading: .loading
        case .failed: .failed
        case .offline(let since): .offline(lastUpdated: since)
        }
    }

    /// The products the person viewed, newest first, as their history keeps them.
    var keepShopping: [SampleProduct] {
        BrowsingHistory(.items).products
    }

    /// The products the person bought before, the latest first.
    var buyAgain: [SampleProduct] {
        Self.boughtBefore.map(SampleShop.product)
    }

    /// Shows the next page of cards.
    mutating func loadMore() {
        shownCount = min(shownCount + Self.pageSize, picks.count)
    }

    /// Loads the home again, from the first page: after a failure, or a pull to refresh.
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

    /// How many of the product with the identifier `id` the cart holds: a binding for its card's stepper. None takes
    /// it out of the cart.
    subscript(quantity id: String) -> Int {
        get { cart[id, default: 0] }
        set { cart[id] = newValue > 0 ? newValue : nil }
    }

    /// Whether the product with the identifier `id` is in the cart.
    func isInCart(_ id: String) -> Bool {
        self[quantity: id] > 0
    }

    /// Puts one of the product with the identifier `id` in the cart, where it isn't already.
    mutating func add(_ id: String) {
        self[quantity: id] = max(self[quantity: id], 1)
    }
}

/// Where the home leads: a product's page, a landing, an aisle's own landing, the search, the sign-in or the history.
enum HomeDestination: Hashable {
    case product(String)
    case landing(LandingState)
    case aisle(String)
    case search
    case signIn
    case history

    /// The page it leads to.
    @MainActor @ViewBuilder var page: some View {
        switch self {
        case .product(let id): ProductDetailPage(state: .variants, product: SampleShop.product(id))
        case .landing(let state): LandingPage(state: state)
        case .aisle(let id): LandingPage(aisle: SampleShop.aisle(id))
        case .search: ProductSearchPage(state: .idle)
        case .signIn: SignInPage(state: .phone)
        case .history: HistoryPage(state: .items)
        }
    }
}

/// The shop's home: where things go and its search over a hero of the shop's offers, shelves made for the person, the
/// shop's aisles and offers, and an endless grid of products picked for them.
///
/// It fills the grid template's top bar with the kit's ``SearchField`` as a button, which opens the shop's search, and
/// under it a ``LocationLine`` and a ``TabStrip`` of the shop's aisles, All first, both marked to fold away while
/// people scroll down the products and come back as they scroll up, the search staying. Its modules are a
/// ``Carousel`` hero of the shop's offers, which moves on by itself, with Pause, each page opening its landing; for a
/// person not signed in, a ``Banner`` that asks them to sign in, in place of the ``Shelf``s of what they viewed and
/// bought before; a shelf of ``CategoryTile``s for the aisles, each opening its own landing; and a shelf of
/// ``PromotionTile``s. Under a ``SectionHeader`` come the ``ProductCard``s, a page at a time, then a line once every
/// one has shown; in a quick shop, a card in the cart shows its stepper. The location line opens a ``LocationPicker``
/// of the person's addresses in a ``SheetTemplate``, or, signed out, the sign-in. The page writes nothing of its own:
/// its parts write theirs.
struct HomePage: View {
    @State private var feed: HomeFeed
    @State private var hero = 0
    @State private var destination: HomeDestination?
    @State private var isChoosingPlace = false
    @State private var isShowingOffers = false

    /// The home in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: HomeState) {
        _feed = State(initialValue: HomeFeed(state))
    }

    var body: some View {
        GridTemplate(phase: feed.phase, refresh: reload, loadMore: nextPage) {
            ForEach(feed.shown) { product in
                ProductCard(
                    product.summary,
                    isSaved: $feed[isSaved: product.id],
                    isInCart: feed.isInCart(product.id),
                    cartQuantity: feed.isQuick ? $feed[quantity: product.id] : nil,
                    onAdd: { feed.add(product.id) },
                    onOpen: { destination = .product(product.id) }
                )
            }
        } filters: {
            SearchField(Text(verbatim: "Search for products")) {
                destination = .search
            }
            LocationLine(Text(verbatim: feed.placeTitle), status: feed.placeStatus) {
                choosePlace()
            }
            .foldsOnScroll()
            TabStrip(selection: $feed.tab, tabs: feed.tabs) { aisle in
                Text(verbatim: aisle?.name ?? "All")
            }
            .foldsOnScroll()
        } modules: {
            ForEach(feed.modules) { module in
                HomeModuleView(module: module, feed: $feed, hero: $hero) { destination = $0 } showOffers: {
                    isShowingOffers = true
                }
            }
        } header: {
            SectionHeader(Text(verbatim: "Picked for You"))
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your home"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                feed.reload()
            }
        } end: {
            Text(verbatim: "That's everything for now")
                .textRole(.secondary)
        }
        .navigationTitle(Text(verbatim: "Home"))
        .navigationDestination(item: $destination) { destination in
            destination.page
        }
        .sheet(isPresented: $isChoosingPlace) {
            SheetTemplate(Text(verbatim: "Deliver To")) {
                LocationPicker(
                    Text(verbatim: "Your addresses"),
                    addresses: SampleShop.addresses,
                    selection: $feed.addressID
                )
            }
        }
        .sheet(isPresented: $isShowingOffers) {
            StandInSheet(
                title: "Offers for You",
                heading: "Every offer in one place",
                systemImage: "tag",
                message: "The shop lists each offer here, with its terms and the code to use it."
            )
        }
    }

    /// Opens where things go: the person's addresses, or, signed out, the sign-in.
    private func choosePlace() {
        if feed.isSignedIn {
            isChoosingPlace = true
        } else {
            destination = .signIn
        }
    }

    /// Loads the home again from the first page, as a pull to refresh asks.
    private func reload() {
        feed.reload()
    }

    /// What reaching the end of the grid does: shows the next page of cards while there's one.
    private var nextPage: (@MainActor () async -> Void)? {
        guard feed.hasMore else { return nil }
        return { feed.loadMore() }
    }
}

#Preview("Home") {
    PagePreview(.home) { (state: HomeState) in
        HomePage(state: state)
    }
}
