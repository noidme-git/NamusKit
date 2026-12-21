import NamusKitCore
import SwiftUI

/// What a shelf shows in each phase, what its heading shows, how many cards show and how wide, what VoiceOver hears
/// and is told, and what its buttons and its scroll do: pure value code, and the seam its views go through.
enum ShelfLook {
    /// What a shelf shows under its heading.
    enum Shown: Hashable, Sendable, CaseIterable {
        /// Placeholder cards, while the app's items load.
        case loading
        /// The app's cards.
        case cards
        /// The app's empty line.
        case empty
        /// The app's failure line, with Try Again where the app can load again.
        case failed
    }

    /// What the log writes of what a shelf shows: the part, and how many cards in a band, none unless it shows cards.
    struct Summary: Hashable, Sendable {
        /// What the shelf shows under its heading.
        let shown: Shown
        /// How many cards it shows.
        let count: CountBand
    }

    /// How much of the next card shows beside the whole ones, as a share of a card's width: a quarter, enough to see
    /// there's more without reading it.
    static let peekShare: CGFloat = 0.25

    /// How much of a card must show for the shelf to count it in view: half.
    static let visibleShare = 0.5

    /// What a shelf whose items stand at `phase` shows, with `itemCount` items: placeholders while loading; the cards
    /// once loaded, or offline with the ones the app last had; the empty line where there are none, or the phase says
    /// so; the failure line once failed. Nil where the app gave no line for what it would show: the shelf is hidden.
    static func shown(_ phase: ContentPhase, itemCount: Int, hasEmptyLine: Bool, hasFailureLine: Bool) -> Shown? {
        switch phase.kind {
        case .loading:
            .loading
        case .loaded, .offline:
            itemCount > 0 ? .cards : hasEmptyLine ? .empty : nil
        case .empty:
            hasEmptyLine ? .empty : nil
        case .failed:
            hasFailureLine ? .failed : nil
        }
    }

    /// What the heading shows over a shelf that shows `shown`: over the cards, the app's `count` of all its items,
    /// never fewer than the `itemCount` it passed, where it gave one, and See all where it gave `onSeeAll`; neither
    /// over placeholders or a line, which have nothing to count or open.
    static func heading(over shown: Shown, count: Int?, itemCount: Int, hasSeeAll: Bool) -> ShelfHeading {
        guard shown == .cards else {
            return ShelfHeading(count: nil, showsSeeAll: false)
        }
        return ShelfHeading(count: count.map { total($0, itemCount: itemCount) }, showsSeeAll: hasSeeAll)
    }

    /// How many items a shelf holds: the app's `count` of all of them, never fewer than the `itemCount` it passed;
    /// those it passed where it gave no count.
    static func total(_ count: Int?, itemCount: Int) -> Int {
        max(count ?? itemCount, itemCount)
    }

    /// The most cards a row shows whole, however wide it is: more than any screen's grid has columns.
    private static let mostWhole: CGFloat = 64

    /// How many cards show whole in a shelf `width` points wide and how wide each is: as many as the theme's grid has
    /// columns at that width, the `layout`'s narrowest column wide or wider, its gutter apart, then a quarter of the
    /// next, so the whole cards, a gutter after each, and the quarter fill the width. Where the theme stacks content,
    /// at accessibility text sizes, one card shows whole, wider. The width class is the shelf's width's, in
    /// `sizeClass`. Before its width is known, a card is the compact grid's narrowest column wide.
    static func columns(
        in width: CGFloat,
        layout: Theme.Layout,
        sizeClass: UserInterfaceSizeClass?,
        stacksContent: Bool
    ) -> ShelfColumns {
        guard width.isFinite, width > 0 else {
            return ShelfColumns(
                whole: 1,
                cardWidth: max(TokenSafety.length(layout.compact.minimumColumnWidth), 1),
                spacing: TokenSafety.length(layout.compact.gutter)
            )
        }
        let metrics = layout[layout.widthClass(forWidth: width, sizeClass: sizeClass)]
        let spacing = TokenSafety.length(metrics.gutter)
        let narrowest = max(TokenSafety.length(metrics.minimumColumnWidth), 1)
        let fit = ((width + spacing) / (narrowest + spacing)).rounded(.down)
        let whole = stacksContent || !(fit >= 1) ? 1 : Int(min(fit, mostWhole))
        let cardWidth = (width - CGFloat(whole) * spacing) / (CGFloat(whole) + peekShare)
        return ShelfColumns(whole: whole, cardWidth: max(cardWidth, 1), spacing: spacing)
    }

    /// What VoiceOver hears of a shelf's cards: a group named by its `title`, holding `count` items, "Picks for you,
    /// 12 items", whose cards keep their own elements.
    static func cardsAccessibility(title: Text, count: Int) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)), value: .kit(KitWords.items(count)))
    }

    /// What the log writes of a shelf that shows `shown`, with `cardCount` items: how many cards in a band, none
    /// unless it shows cards.
    static func summary(_ shown: Shown, cardCount: Int) -> Summary {
        Summary(shown: shown, count: CountBand(shown == .cards ? cardCount : 0))
    }

    /// Whether VoiceOver is told the shelf failed, as it goes from showing `old` to showing `new`: where its failure
    /// line comes after something else, as when a load or a try again fails while people are on the screen. A shelf
    /// that shows a failure from the start is read as it is.
    static func announcesFailure(from old: Shown, to new: Shown) -> Bool {
        new == .failed && old != .failed
    }

    /// Announces "Couldn't load" in `locale` through `announcer`: the environment's, which is the system's unless a
    /// test puts its own.
    @MainActor
    static func announceFailure(in locale: Locale, through announcer: Announcer) {
        announcer.announce(SpokenTitle.resource(KitWords.couldNotLoad).resolved(in: locale))
    }

    /// What a tap on See all does: writes it, then runs the app's `onSeeAll`.
    static func seeAll(events: ShelfEvents, onSeeAll: () -> Void) {
        events.seeAllTapped()
        onSeeAll()
    }

    /// What a tap on Try Again does: writes it, then runs the app's `onRetry`.
    static func retry(events: ShelfEvents, onRetry: () -> Void) {
        events.retryTapped()
        onRetry()
    }

    /// What the row does as the cards in view change, the last among them where `isShown`: through `scroll`, writes
    /// each scroll that brings the last card into view.
    static func lastCard(isShown: Bool, scroll: inout ShelfScroll, events: ShelfEvents) {
        if scroll.lastCard(isShown: isShown) {
            events.scrolledToEnd()
        }
    }
}

/// What a shelf's heading shows besides its title: a count, and See all.
struct ShelfHeading: Hashable, Sendable {
    /// The count after the title; nil for none.
    let count: Int?
    /// Whether See all shows at the heading's trailing edge.
    let showsSeeAll: Bool
}

/// How a shelf's cards fit its width: how many show whole, how wide each is, and the space between two.
struct ShelfColumns: Hashable, Sendable {
    /// How many cards show whole, beside a quarter of the next.
    let whole: Int
    /// How wide every card is, in points.
    let cardWidth: CGFloat
    /// The space between two cards, in points: the theme's gutter.
    let spacing: CGFloat
}

/// Where a shelf's scroll stands, told each change of its phase and of whether its last card shows: so a scroll that
/// brings the last card into view counts once, and the last card shown without a scroll, as when every card fits or
/// the app adds or removes items, doesn't count. Pure value code.
struct ShelfScroll: Hashable, Sendable {
    /// Whether the row is scrolling, by a person's swipe, its momentum, or VoiceOver moving to a card.
    private var isScrolling = false
    /// Whether the last card showed when last told; nil before the row first says.
    private var showsLastCard: Bool?

    /// The row's scroll moved to `phase`.
    mutating func step(_ phase: ScrollPhase) {
        switch phase {
        case .idle: isScrolling = false
        default: isScrolling = true
        }
    }

    /// The last card shows, where `isShown`, or doesn't: whether a scroll just brought it into view.
    mutating func lastCard(isShown: Bool) -> Bool {
        defer { showsLastCard = isShown }
        return isShown && showsLastCard == false && isScrolling
    }
}

/// What a shelf writes to the log, under "ui.shelf": what it shows and how many cards in a band, as it appears, as
/// either changes and as it goes; a failure shown; See all and Try Again; and each scroll that brings its last card
/// into view. Never its title, the app's words or an item's identifier.
struct ShelfEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.shelf"

    /// Events written to `log`, under the shelf's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The shelf appeared showing `summary`: at debug, and a warning too where it shows its failure line.
    func appeared(_ summary: ShelfLook.Summary) {
        log.debug("appeared shown=\(name: summary.shown) count=\(name: summary.count)")
        if summary.shown == .failed {
            failedShown()
        }
    }

    /// What the shelf shows changed to `summary`: at debug, and a warning too where it's the failure line.
    func changed(_ summary: ShelfLook.Summary) {
        log.debug("changed shown=\(name: summary.shown) count=\(name: summary.count)")
        if summary.shown == .failed {
            failedShown()
        }
    }

    /// The shelf went: hidden by its phase, or gone with its screen.
    func disappeared() {
        log.debug("disappeared")
    }

    /// The shelf shows the app's failure line: a warning, so a failure people saw stands out in the log.
    func failedShown() {
        log.warning("failedShown")
    }

    /// People tapped See all.
    func seeAllTapped() {
        log.info("seeAllTapped")
    }

    /// People tapped Try Again.
    func retryTapped() {
        log.info("retryTapped")
    }

    /// A scroll brought the last card into view.
    func scrolledToEnd() {
        log.debug("scrolledToEnd")
    }
}
