import NamusKitCore
import SwiftUI

/// What a shelf shows in each phase, what its heading shows, how many cards show and how wide, what VoiceOver hears,
/// and what its buttons and its scroll do: pure value code, and the seam its views go through.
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
    /// never fewer than the `itemCount` it passed, where it gave one, and See All where it gave `onSeeAll`; neither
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
    /// columns at that width, its gutter apart, each as wide as the whole cards, a gutter after each, and the
    /// `tokens`' share of the next card fill the width, a quarter unless they say otherwise. So a card can be narrower
    /// than the `layout`'s narrowest column, as the share of the next takes room. Where the theme stacks content, at
    /// accessibility text sizes, one card shows whole, wider. The width class is the screen's, as a template around
    /// the shelf lays out at it: the shelf sits between the screen's margins, so it asks with its width and the
    /// regular margins (``Theme/Layout/widthClass(forContentWidth:sizeClass:)``). Before its width is known, a card
    /// is the compact grid's narrowest column wide.
    static func columns(
        in width: CGFloat,
        layout: Theme.Layout,
        sizeClass: UserInterfaceSizeClass?,
        stacksContent: Bool,
        tokens: ShelfTokens
    ) -> ShelfColumns {
        guard width.isFinite, width > 0 else {
            return ShelfColumns(
                whole: 1,
                cardWidth: max(TokenSafety.length(layout.compact.minimumColumnWidth), 1),
                spacing: TokenSafety.length(layout.compact.gutter)
            )
        }
        let metrics = layout[layout.widthClass(forContentWidth: width, sizeClass: sizeClass)]
        let spacing = TokenSafety.length(metrics.gutter)
        let narrowest = max(TokenSafety.length(metrics.minimumColumnWidth), 1)
        let peek = TokenSafety.share(tokens.peekShare ?? ShelfTokens.standardPeekShare)
        let fit = ((width + spacing) / (narrowest + spacing)).rounded(.down)
        let whole = stacksContent || !(fit >= 1) ? 1 : Int(min(fit, mostWhole))
        let cardWidth = (width - CGFloat(whole) * spacing) / (CGFloat(whole) + peek)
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

    /// What a tap on See All does: writes it, then runs the app's `onSeeAll`.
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

/// What a shelf's heading shows besides its title: a count, and See All.
struct ShelfHeading: Hashable, Sendable {
    /// The count after the title; nil for none.
    let count: Int?
    /// Whether See All shows at the heading's trailing edge.
    let showsSeeAll: Bool
}

/// How a shelf's cards fit its width: how many show whole, how wide each is, and the space between two.
struct ShelfColumns: Hashable, Sendable {
    /// How many cards show whole, beside part of the next.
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

/// A shelf's own Try Again, kept from the tap until what the shelf shows settles, so VoiceOver is told how what a
/// person asked for went, and never of a failure nobody asked for, such as a refresh in the background: that one is
/// read when VoiceOver reaches the failure line. Pure value code.
struct ShelfRetry: Hashable, Sendable {
    /// Whether people tapped Try Again and the shelf hasn't shown how it went yet.
    private var isPending = false

    /// People tapped Try Again.
    mutating func tapped() {
        isPending = true
    }

    /// The shelf now shows `shown`: whether VoiceOver is told that loading again failed. Placeholders keep the tap,
    /// as the app loads again; what follows settles it, and only the failure line again is told.
    mutating func settles(showing shown: ShelfLook.Shown) -> Bool {
        guard isPending, shown != .loading else { return false }
        isPending = false
        return shown == .failed
    }
}

/// What a shelf writes to the log, under "ui.shelf": what it shows and how many cards in a band, as it appears, as
/// either changes and as it goes; a failure shown; See All and Try Again; and each scroll that brings its last card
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

    /// People tapped See All.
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
