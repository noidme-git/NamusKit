import NamusKitUI
import SwiftUI

/// The states the shop's deals are shown in, each a moment of the same sale: before it starts, while it runs, while
/// few of each deal are left, once each has sold out, and after it ends.
enum DealsState: PageState {
    case upcoming
    case live
    case almostGone
    case soldOut
    case ended

    static let gallery = DealsState.live
}

/// A product at a lower price for a while, as the shop holds it: when it starts and ends, how many are left and how
/// much of it people have claimed. Neither moment ever moves.
struct SampleDeal: Identifiable, Equatable {
    /// The product on offer.
    let product: SampleProduct
    /// How much lower than the product's own price it is, as a whole percentage.
    let discount: Int
    /// When it starts.
    let start: Date
    /// When it ends.
    let end: Date
    /// How many are left, as the shop counts them.
    let stock: StockStatus
    /// How much of it people have claimed, from 0 to 1; nil before it starts, when nobody can.
    let claimed: Double?

    /// The product's identifier.
    var id: String {
        product.id
    }

    /// The deal's price: the product's own, less its discount, in whole rupees.
    var price: Decimal {
        var lowered = product.price * Decimal(100 - discount) / 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &lowered, 0, .down)
        return rounded
    }

    /// The product as its card shows it on the deal: the deal's price against the product's own, and what's left.
    var summary: ProductSummary {
        var summary = product.summary
        summary.price = Pricing(SampleShop.rupees(price))
        summary.originalPrice = SampleShop.rupees(product.price)
        summary.stock = stock
        return summary
    }

    /// Where the deal stands at `date`, as its card shows it.
    func phase(at date: Date) -> DealCardPhase {
        DealCardLook.phase(at: date, opens: start, ends: end, stock: stock)
    }
}

/// The shop's deals, the aisle chosen and the deals a person asked to hear about. A value the page keeps; every
/// change a person makes goes through it.
struct Deals: Equatable {
    /// A shelf of the deals that come next, under its title.
    struct Next: Equatable {
        /// What it's called: what comes next.
        let title: String
        /// Its deals, the soonest first.
        let deals: [SampleDeal]
    }

    /// How many deals each shelf holds.
    static let shelfSize = 6
    /// How many deals Deal of the Day holds.
    static let featuredSize = 4

    /// Every deal, in the shop's order.
    let deals: [SampleDeal]
    private var notified: Set<String> = []

    /// The aisle chosen: one with deals, or nil for All.
    var tab: SampleShop.Aisle?

    /// The deals in `state`, at `now`: their starts, ends and stock are set from it, so their countdowns run to them in
    /// real time.
    init(_ state: DealsState, now: Date) {
        deals = DealListing.sale.enumerated().map { index, listing in
            let window = state.window(hours: listing.hours, now: now)
            return SampleDeal(
                product: SampleShop.product(listing.productID),
                discount: listing.discount,
                start: window.start,
                end: window.end,
                stock: state.stock(left: listing.left),
                claimed: state.claimed(at: index)
            )
        }
    }

    /// Its tabs: All, then each aisle with a deal, in the shop's order.
    var tabs: [SampleShop.Aisle?] {
        [nil] + SampleShop.aisles.filter { aisle in deals.contains { aisle.productIDs.contains($0.id) } }
    }

    /// The deals of the aisle chosen, in the shop's order.
    var picks: [SampleDeal] {
        guard let tab else { return deals }
        return deals.filter { tab.productIDs.contains($0.id) }
    }

    /// Deal of the Day: the biggest discounts, the biggest first.
    var featured: [SampleDeal] {
        Array(deals.sorted { $0.discount > $1.discount }.prefix(Self.featuredSize))
    }

    /// When the page draws again: as it shows, then at each deal's start and end still to come, where a deal's card
    /// changes phase, so Notify Me and what comes next move on with the cards.
    var schedule: MomentsSchedule {
        MomentsSchedule(moments: deals.flatMap { [$0.start, $0.end] })
    }

    /// The deals that come next at `date`, the soonest first: those still to start, by their start, before the sale;
    /// those still to be had, by their end, while it runs; none once none can be had.
    func next(at date: Date) -> Next {
        let upcoming = deals.filter { $0.phase(at: date) == .upcoming }
        if !upcoming.isEmpty {
            let soonest = upcoming.sorted { $0.start < $1.start }
            return Next(title: "Starting Soon", deals: Array(soonest.prefix(Self.shelfSize)))
        }
        let open = deals.filter { [.live, .almostGone].contains($0.phase(at: date)) }
        return Next(title: "Ending Soon", deals: Array(open.sorted { $0.end < $1.end }.prefix(Self.shelfSize)))
    }

    /// Whether the deal with the identifier `id` offers Notify Me at `date`: before it starts, only.
    func offersNotify(_ id: String, at date: Date) -> Bool {
        deals.first { $0.id == id }?.phase(at: date) == .upcoming
    }

    /// Whether the person asked to hear when the deal with the identifier `id` starts: a binding for its Notify Me.
    subscript(isNotified id: String) -> Bool {
        get { notified.contains(id) }
        set {
            if newValue {
                notified.insert(id)
            } else {
                notified.remove(id)
            }
        }
    }
}

/// One of the sale's deals as the shop lists it: the product, its discount, the hours to its own start or end, and how
/// many are left of it once few are.
private struct DealListing {
    /// The sale's deals, in the shop's order.
    static let sale = [
        DealListing(productID: "p01", discount: 40, hours: 5, left: 3),
        DealListing(productID: "p02", discount: 25, hours: 2, left: 1),
        DealListing(productID: "p03", discount: 30, hours: 7, left: 2),
        DealListing(productID: "p04", discount: 50, hours: 1, left: 4),
        DealListing(productID: "p07", discount: 20, hours: 4, left: 5),
        DealListing(productID: "p08", discount: 35, hours: 6, left: 2),
        DealListing(productID: "p13", discount: 45, hours: 3, left: 3),
        DealListing(productID: "p24", discount: 30, hours: 8, left: 1)
    ]

    let productID: String
    let discount: Int
    let hours: Double
    let left: Int
}

extension DealsState {
    /// When a deal `hours` from its own start or end starts and ends in this state, at `now`: a day long from `hours`
    /// ahead before the sale; started two hours ago and ending `hours` ahead while it runs; ended `hours` ago after it.
    fileprivate func window(hours: Double, now: Date) -> (start: Date, end: Date) {
        let hour: TimeInterval = 3_600
        switch self {
        case .upcoming:
            let start = now.addingTimeInterval(hours * hour)
            return (start, start.addingTimeInterval(24 * hour))
        case .live, .almostGone, .soldOut:
            return (now.addingTimeInterval(-2 * hour), now.addingTimeInterval(hours * hour))
        case .ended:
            return (now.addingTimeInterval(-30 * hour), now.addingTimeInterval(-hours * hour))
        }
    }

    /// What's left of a deal in this state, `left` of it once few are.
    fileprivate func stock(left: Int) -> StockStatus {
        switch self {
        case .almostGone: .limited(remaining: left)
        case .soldOut: .outOfStock
        case .upcoming, .live, .ended: .inStock
        }
    }

    /// How much of the deal at `index` people have claimed in this state; nil before it starts.
    fileprivate func claimed(at index: Int) -> Double? {
        switch self {
        case .upcoming: nil
        case .live: 0.2 + Double(index) * 0.08
        case .almostGone: 0.8 + Double(index % 3) * 0.05
        case .soldOut: 1
        case .ended: 0.7
        }
    }
}

/// The shop's deals: a tab for each aisle with deals, All first; Deal of the Day, the biggest discounts; a shelf of
/// the deals that come next; and every deal of the aisle chosen in the grid.
///
/// It fills the grid template with a ``TabStrip`` in its top bar, two ``Shelf``s of ``DealCard``s and the cards in the
/// grid. Each card shows its deal's phase from the deal's real start, end and stock: the time to its start, the time
/// to its end, how many are really left, that it sold out, or that it ended; it never invents urgency. Before a deal
/// starts, its card offers Notify Me, a toggle in ``ChipToggleStyle``. The page draws again at each deal's start and
/// end, its ``Deals/schedule``, so Notify Me and the second shelf keep the cards' time. A card opens the product's
/// page. The page writes nothing of its own: the tab strip writes each tab chosen, the cards each opening and their
/// phases, and Notify Me its taps.
struct DealsPage: View {
    @State private var deals: Deals
    @State private var opened: String?

    @Environment(\.resolvedTheme) private var theme

    /// The deals in `state`, at `now`, the real moment by default, from which the deals' starts and ends are set. The
    /// state sets the page up once, as it opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: DealsState, now: Date = .now) {
        _deals = State(initialValue: Deals(state, now: now))
    }

    var body: some View {
        TimelineView(deals.schedule) { context in
            let next = deals.next(at: context.date)
            GridTemplate {
                ForEach(deals.picks) { deal in
                    cell(deal, at: context.date)
                }
            } filters: {
                TabStrip(selection: $deals.tab, tabs: deals.tabs) { aisle in
                    Text(verbatim: aisle?.name ?? "All")
                }
            } modules: {
                Shelf(Text(verbatim: "Deal of the Day"), items: deals.featured) { deal in
                    cell(deal, at: context.date)
                }
                Shelf(Text(verbatim: next.title), items: next.deals) { deal in
                    cell(deal, at: context.date)
                }
            } header: {
                CountText(deals.picks.count) { count in
                    Text(verbatim: count == 1 ? "deal" : "deals")
                }
                .textRole(.secondary)
            }
        }
        .navigationTitle(Text(verbatim: "Deals"))
        .navigationDestination(item: $opened) { id in
            ProductDetailPage(state: .variants, product: SampleShop.product(id))
        }
    }

    /// `deal`'s card, with Notify Me under it while, at `date`, it's still to start.
    private func cell(_ deal: SampleDeal, at date: Date) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            card(deal)
            if deals.offersNotify(deal.id, at: date) {
                Toggle(isOn: $deals[isNotified: deal.id]) {
                    Label {
                        Text(verbatim: "Notify Me")
                    } icon: {
                        Icon(systemImage: "bell")
                    }
                }
                .toggleStyle(.chip)
            }
        }
    }

    /// `deal`'s card, which opens the product's page.
    private func card(_ deal: SampleDeal) -> some View {
        DealCard(
            deal.summary,
            opening: DealCard.Opening(deal.start, label: Text(verbatim: "Starts in")),
            ends: deal.end,
            endedText: Text(verbatim: "Deal ended"),
            claimed: deal.claimed.map { DealCard.Claim($0, label: Text(verbatim: "Claimed")) }
        ) {
            opened = deal.id
        }
    }
}

#Preview("Deals") {
    PagePreview(.deals) { (state: DealsState) in
        DealsPage(state: state)
    }
}
