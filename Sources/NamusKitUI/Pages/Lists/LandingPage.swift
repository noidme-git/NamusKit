import SwiftUI

/// The states a landing is shown in: a category's aisles; a sale over the whole shop before it starts, while it runs
/// and once it has ended; and a category with nothing in it yet.
enum LandingState: PageState {
    case category
    case saleUpcoming
    case saleLive
    case saleEnded
    case emptyCategory

    static let gallery = LandingState.category
}

/// A sale with a real start and end, as the shop holds them: upcoming before its start, live until its end, then
/// ended. Neither moment ever moves.
struct SaleEvent: Equatable {
    /// Where a sale stands at a moment.
    enum Phase: Equatable {
        /// Before its start.
        case upcoming
        /// From its start until its end.
        case live
        /// From its end.
        case ended
    }

    /// When it starts.
    let start: Date
    /// When it ends.
    let end: Date

    /// Where the sale stands at `date`.
    func phase(at date: Date) -> Phase {
        date < start ? .upcoming : date < end ? .live : .ended
    }

    /// What its countdown shows in one phase: the words before it, the moment it runs to, the words once that moment
    /// passes, and how near that moment it warns.
    struct Line: Equatable {
        /// The words before the time left, which VoiceOver hears first; nil once the sale has ended, when the
        /// countdown's own words say so.
        let lead: String?
        /// The moment it runs to.
        let end: Date
        /// What it shows once that moment passes.
        let endedText: String
        /// How much time left turns it the warning's colour and has VoiceOver say it ends soon.
        let warningBelow: Duration
    }

    /// The last stretch of a live sale in which its countdown warns that the sale ends soon.
    static let endingWarning = Duration.seconds(3_600)

    /// What its countdown shows at `date`: before the start, the time to it, which never warns, since nothing ends
    /// then; from the start, the time to the end, warning in the sale's last hour; from the end, that it ended.
    func countdown(at date: Date) -> Line {
        switch phase(at: date) {
        case .upcoming:
            Line(lead: "Sale starts in", end: start, endedText: "Starting now", warningBelow: .zero)
        case .live:
            Line(lead: "Sale ends in", end: end, endedText: "Sale ended", warningBelow: Self.endingWarning)
        case .ended:
            Line(lead: nil, end: end, endedText: "Sale ended", warningBelow: Self.endingWarning)
        }
    }

    /// When its page draws it again: as it shows, then as it starts and as it ends.
    var schedule: MomentsSchedule {
        MomentsSchedule(moments: [start, end])
    }
}

/// What a landing shows: its title, its aisles, the sale it's for where it's one, the tab chosen, and its products a
/// page at a time, with which are saved. A value the page keeps; every change a person makes goes through it.
struct Landing: Equatable {
    /// How many cards show at first, and how many more each time the end of the grid comes into view.
    static let pageSize = 12
    /// How many products its shelf holds.
    static let shelfSize = 6

    /// What it's called, as its title says.
    let title: String
    /// The aisles it holds, in the shop's order; none for a category with nothing in it yet.
    let aisles: [SampleShop.Aisle]
    /// The sale it's for; nil for a category.
    let sale: SaleEvent?
    private var saved: Set<String> = []
    private(set) var shownCount = Landing.pageSize

    /// The tab chosen: one of its aisles, or nil for All. A change starts the grid again from its first page.
    var tab: SampleShop.Aisle? {
        didSet { shownCount = Self.pageSize }
    }

    /// The landing as `state` shows it, at `now`: a sale's start and end are set from it, so its countdown runs to them
    /// in real time, three days apart.
    init(_ state: LandingState, now: Date) {
        let hour: TimeInterval = 3_600
        switch state {
        case .category:
            title = "Fashion"
            aisles = ["clothing", "accessories", "footwear"].map(SampleShop.aisle)
            sale = nil
        case .saleUpcoming, .saleLive, .saleEnded:
            title = "Winter Sale"
            aisles = SampleShop.aisles
            let start = switch state {
            case .saleUpcoming: now.addingTimeInterval(2.5 * hour)
            case .saleLive: now.addingTimeInterval(-20 * hour)
            default: now.addingTimeInterval(-73 * hour)
            }
            sale = SaleEvent(start: start, end: start.addingTimeInterval(72 * hour))
        case .emptyCategory:
            title = "New Arrivals"
            aisles = []
            sale = nil
        }
        tab = nil
    }

    /// The landing of one of the shop's aisles, as its tile on the home opens it: its products alone, under its name.
    init(aisle: SampleShop.Aisle) {
        title = aisle.name
        aisles = [aisle]
        sale = nil
        tab = nil
    }

    /// Its art, at the top, named by what it's for.
    var art: ImageReference {
        ImageReference(id: "landing-\(title)", accessibilityLabel: Text(verbatim: title))
    }

    /// Its tabs: All, then each of its aisles; none where it has one aisle or none, as there's nothing to choose.
    var tabs: [SampleShop.Aisle?] {
        aisles.count < 2 ? [] : [nil] + aisles
    }

    /// Every product of its aisles, in the order the shop ranks them.
    var products: [SampleProduct] {
        SampleShop.products.filter { product in aisles.contains { $0.productIDs.contains(product.id) } }
    }

    /// The products of the tab chosen, in the shop's order.
    var picks: [SampleProduct] {
        tab?.products ?? products
    }

    /// The products the grid shows so far.
    var shown: [SampleProduct] {
        Array(picks.prefix(shownCount))
    }

    /// Whether there are more to show when the end comes into view.
    var hasMore: Bool {
        shownCount < picks.count
    }

    /// What the grid shows: the cards, or the empty page where it holds nothing.
    var phase: ContentPhase {
        products.isEmpty ? .empty : .loaded
    }

    /// Its best-rated products, for its shelf: the highest average first and, among equals, the most rated.
    var topRated: [SampleProduct] {
        Array(products.sorted { ($0.rating, $0.ratings) > ($1.rating, $1.ratings) }.prefix(Self.shelfSize))
    }

    /// Shows the next page of cards.
    mutating func loadMore() {
        shownCount = min(shownCount + Self.pageSize, picks.count)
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
}

/// A landing a person comes to from the home: an aisle's products, a category's aisles, or a sale over the whole shop,
/// under its art.
///
/// It fills the grid template with the landing's art and, for a sale, a ``Countdown`` to its real start, then to its
/// real end, then the words that it ended, moving on as each moment passes; a ``Shelf`` of its best-rated products as
/// compact ``ProductCard``s; where it has several aisles, a ``TabStrip`` of them in the template's top bar, All first,
/// which shows one aisle's products in the grid; how many there are; and the cards, a page at a time. A category with
/// nothing in it shows an ``EmptyState``. A card opens the product's page. The page writes nothing of its own: the tab
/// strip writes each tab chosen, by its place, and the countdown its phase.
struct LandingPage: View {
    @State private var landing: Landing
    @State private var opened: String?

    /// The landing in `state`, opened at `now`, the real moment by default, from which a sale's start and end are set.
    /// The state sets the page up once, as it opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: LandingState, now: Date = .now) {
        _landing = State(initialValue: Landing(state, now: now))
    }

    /// The landing of `aisle`, as its tile on the home opens it.
    init(aisle: SampleShop.Aisle) {
        _landing = State(initialValue: Landing(aisle: aisle))
    }

    var body: some View {
        GridTemplate(phase: landing.phase, loadMore: nextPage) {
            ForEach(landing.shown) { product in
                ProductCard(product.summary, isSaved: $landing[isSaved: product.id], onOpen: { opened = product.id })
            }
        } filters: {
            if !landing.tabs.isEmpty {
                TabStrip(selection: $landing.tab, tabs: landing.tabs) { aisle in
                    Text(verbatim: aisle?.name ?? "All")
                }
            }
        } modules: {
            LandingArt(art: landing.art)
            if let sale = landing.sale {
                SaleCountdown(sale: sale)
            }
            Shelf(Text(verbatim: "Top Rated"), items: landing.topRated) { product in
                ProductCard(product.summary, onOpen: { opened = product.id })
                    .productCardStyle(.compact)
            }
        } header: {
            CountText(landing.picks.count) { count in
                Text(verbatim: count == 1 ? "product" : "products")
            }
            .textRole(.secondary)
        } empty: {
            EmptyState(
                Text(verbatim: "Nothing here yet"),
                systemImage: "shippingbox",
                description: Text(verbatim: "New products show here as they arrive.")
            )
        }
        .navigationTitle(Text(verbatim: landing.title))
        .navigationDestination(item: $opened) { id in
            ProductDetailPage(state: .variants, product: SampleShop.product(id))
        }
    }

    /// What reaching the end of the grid does: shows the next page of cards while there's one.
    private var nextPage: (@MainActor () async -> Void)? {
        guard landing.hasMore else { return nil }
        return { landing.loadMore() }
    }
}

/// A landing's art across its top, in the theme's large corners, read by what it's for.
private struct LandingArt: View {
    /// The art's width for each point of its height, as the shop draws its banners.
    static let aspectRatio: CGFloat = 2

    let art: ImageReference

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        LoadedImage(art)
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
            .clipShape(.rect(cornerRadius: theme.corners.large))
    }
}

/// A sale's countdown under the landing's art, as ``SaleEvent/countdown(at:)`` gives it for each phase: to its start
/// before it, then to its end, each after words that say which, the two one element VoiceOver hears as the words, then
/// the countdown's own, "Sale starts in, Time left, 2 hours, 30 minutes"; then the words that it ended. The page draws
/// it again as the sale starts and as it ends, and the words stack over the time at accessibility text sizes.
private struct SaleCountdown: View {
    let sale: SaleEvent

    @Environment(\.resolvedTheme) private var theme

    /// What VoiceOver hears of a countdown after `lead`: one element, read by the lead words, then by the countdown's
    /// own name and time left, so it says whether the sale starts or ends then.
    static func accessibility(lead: String) -> ViewAccessibility {
        ViewAccessibility(element: .combined, label: .wordsThenOwn(.given(Text(verbatim: lead))))
    }

    var body: some View {
        TimelineView(sale.schedule) { context in
            let line = sale.countdown(at: context.date)
            let countdown = Countdown(
                until: line.end,
                endedText: Text(verbatim: line.endedText),
                warningBelow: line.warningBelow
            )
            if let lead = line.lead {
                let layout = theme.sideBySideLayout(spacing: theme.spacing.small, stackedSpacing: theme.spacing.small)
                layout {
                    Text(verbatim: lead)
                        .textRole(.secondary)
                        .viewAccessibility(.hidden)
                    countdown
                }
                .viewAccessibility(Self.accessibility(lead: lead))
            } else {
                countdown
            }
        }
    }
}

#Preview("Landing") {
    PagePreview(.landing) { (state: LandingState) in
        LandingPage(state: state)
    }
}
