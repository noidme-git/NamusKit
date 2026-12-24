import NamusKitCore
import SwiftUI

/// A titled row of cards that scrolls sideways, a quarter of the next card showing at its trailing edge: picks for a
/// person, what they looked at lately, deals, things to buy again, stores nearby.
///
/// ```swift
/// Shelf("Picks for you", items: picks, phase: phase) { product in
///     ProductCard(product) { open(product) }
///         .productCardStyle(.compact)
/// } onSeeAll: {
///     showAllPicks()
/// }
/// ```
///
/// The app passes its items in the order they show, a card for each, and where they stand as a ``ContentPhase``; the
/// shelf orders and filters nothing. It shows as many whole cards as the theme's grid has columns at its width, at
/// the width class of the screen it's in, a gutter apart, each narrowed so part of the next card shows, a quarter
/// unless its ``ShelfTokens`` say otherwise, and people see there are more; at accessibility text sizes one card shows
/// whole, wider. Every card is as wide as the others; cards of one height keep the row still as it scrolls. A scroll
/// comes to rest with a card at the leading edge.
///
/// - States: loading, which shows placeholder cards; cards, one or many; empty, which shows the app's `empty` line
///   under the title, or nothing at all where the app gives none; failed, which shows the app's `failure` line with
///   Try Again where the app gives `onRetry`, or nothing at all where it gives no line. Offline, it keeps the cards
///   the app last had.
/// - Interactions: scroll; See All, at the heading's trailing edge, over the cards and only where the app gives
///   `onSeeAll`; Try Again; the cards' own taps.
///
/// VoiceOver reads the title, with the app's count where it gives one, as a heading, then See All as a button, then
/// the cards as a group named by the title, with how many items it holds: "Picks for you, 12 items". Each card reads
/// as it reads anywhere, and the row scrolls to the card VoiceOver moves to. While loading, the placeholders read as
/// one "Loading" element. Try Again moves VoiceOver's focus to the heading, which stays as the button goes, and where
/// loading again fails, VoiceOver announces "Still couldn't load"; a failure nobody asked for, such as a refresh's, is
/// read when VoiceOver reaches its line. At the accessibility text sizes the heading wraps and puts See All under the
/// title, and the failure line puts Try Again under it. The row starts at the leading edge, so it starts on the right
/// in right-to-left languages.
///
/// It keeps no margins of its own: put it where a screen's content goes, between the screen's margins, as a
/// template's is. Its cards start at its leading edge and, as they scroll, draw past its edges to the screen's, so
/// don't put it inside a card or in a column beside another.
///
/// It writes to the log under "ui.shelf": at debug, what it shows and how many cards, in a band, as it appears and as
/// either changes, that it went, and each scroll that brings its last card into view; at warning, each time its
/// failure line shows; at info, See All and Try Again. Never its title, the app's words or an item's identifier; its
/// heading writes its own action, and each card its own.
///
/// Don't use it for photos to swipe through one at a time: that's a ``Carousel``. Don't use it for a section's photos
/// and videos: that's a ``ThumbnailStrip``. Don't use it for every result of a search: that's a ``GridTemplate``.
///
/// - Made of: a ``SectionHeader``; a row that scrolls sideways of the app's cards; while loading, placeholder cards
///   of ``SkeletonBlock``s under `skeleton(_:)`; once failed, the app's line and a ``TextButtonStyle`` button.
/// - Used by: an app's home, product and landing pages.
public struct Shelf<Data: RandomAccessCollection, Card: View>: View where Data.Element: Identifiable {
    private let title: Text
    private let count: Int?
    private let items: Data
    private let phase: ContentPhase
    private let empty: Text?
    private let failure: Text?
    private let onRetry: (() -> Void)?
    private let onSeeAll: (() -> Void)?
    private let card: (Data.Element) -> Card

    /// Creates a shelf titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the cards are, such as "Picks for you": the heading, and VoiceOver's name for the cards.
    ///   - count: How many items there are in all, shown after the title over the cards, which may be more than
    ///     `items`, never fewer; nil, the default, shows no count.
    ///   - items: The items the shelf shows, a card each, in the order they show.
    ///   - phase: Where the items stand: loaded by default.
    ///   - empty: The line shown under the title when there are no items; nil, the default, hides the shelf then.
    ///   - failure: The line shown under the title when the items failed to load; nil, the default, hides the shelf
    ///     then.
    ///   - card: The card for an item.
    ///   - onRetry: Loads the items again; with it and `failure`, the failure line has Try Again.
    ///   - onSeeAll: Shows every item; with it, the heading has See All over the cards.
    public init(
        _ titleKey: LocalizedStringKey,
        count: Int? = nil,
        items: Data,
        phase: ContentPhase = .loaded,
        empty: Text? = nil,
        failure: Text? = nil,
        @ViewBuilder card: @escaping (Data.Element) -> Card,
        onRetry: (() -> Void)? = nil,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.init(
            Text(titleKey),
            count: count,
            items: items,
            phase: phase,
            empty: empty,
            failure: failure,
            card: card,
            onRetry: onRetry,
            onSeeAll: onSeeAll
        )
    }

    /// Creates a shelf titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        count: Int? = nil,
        items: Data,
        phase: ContentPhase = .loaded,
        empty: Text? = nil,
        failure: Text? = nil,
        @ViewBuilder card: @escaping (Data.Element) -> Card,
        onRetry: (() -> Void)? = nil,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.init(
            Text(titleResource),
            count: count,
            items: items,
            phase: phase,
            empty: empty,
            failure: failure,
            card: card,
            onRetry: onRetry,
            onSeeAll: onSeeAll
        )
    }

    /// Creates a shelf titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        count: Int? = nil,
        items: Data,
        phase: ContentPhase = .loaded,
        empty: Text? = nil,
        failure: Text? = nil,
        @ViewBuilder card: @escaping (Data.Element) -> Card,
        onRetry: (() -> Void)? = nil,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.init(
            Text(title),
            count: count,
            items: items,
            phase: phase,
            empty: empty,
            failure: failure,
            card: card,
            onRetry: onRetry,
            onSeeAll: onSeeAll
        )
    }

    /// Creates a shelf titled by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: What the cards are: the heading, and VoiceOver's name for the cards.
    ///   - count: How many items there are in all, shown after the title over the cards, which may be more than
    ///     `items`, never fewer; nil, the default, shows no count.
    ///   - items: The items the shelf shows, a card each, in the order they show.
    ///   - phase: Where the items stand: loaded by default.
    ///   - empty: The line shown under the title when there are no items; nil, the default, hides the shelf then.
    ///   - failure: The line shown under the title when the items failed to load; nil, the default, hides the shelf
    ///     then.
    ///   - card: The card for an item.
    ///   - onRetry: Loads the items again; with it and `failure`, the failure line has Try Again.
    ///   - onSeeAll: Shows every item; with it, the heading has See All over the cards.
    public init(
        _ title: Text,
        count: Int? = nil,
        items: Data,
        phase: ContentPhase = .loaded,
        empty: Text? = nil,
        failure: Text? = nil,
        @ViewBuilder card: @escaping (Data.Element) -> Card,
        onRetry: (() -> Void)? = nil,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.title = title
        self.count = count
        self.items = items
        self.phase = phase
        self.empty = empty
        self.failure = failure
        self.onRetry = onRetry
        self.onSeeAll = onSeeAll
        self.card = card
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.announcer) private var announcer
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    /// The shelf's width as last laid out, which its cards' width comes from; none before its first layout.
    @State private var width: CGFloat = 0
    /// Where the row's scroll stands, so a scroll that brings the last card into view is written once.
    @State private var scroll = ShelfScroll()
    /// The shelf's own Try Again, kept until what it shows settles, so only a failure that follows it is announced.
    @State private var retry = ShelfRetry()
    /// VoiceOver's focus on the heading, moved there as Try Again goes, so it isn't lost with the button.
    @AccessibilityFocusState private var isHeadingFocused: Bool

    /// The heading over the placeholders, the cards, or the app's line; nothing where the phase hides the shelf.
    public var body: some View {
        let shown = ShelfLook.shown(
            phase,
            itemCount: items.count,
            hasEmptyLine: empty != nil,
            hasFailureLine: failure != nil
        )
        if let shown {
            let events = ShelfEvents(log: log)
            let heading = ShelfLook.heading(
                over: shown,
                count: count,
                itemCount: items.count,
                hasSeeAll: onSeeAll != nil
            )
            let columns = ShelfLook.columns(
                in: width,
                layout: theme.layout,
                sizeClass: sizeClass,
                stacksContent: theme.stacksContent,
                tokens: theme.components.shelf
            )
            VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                SectionHeader(
                    title,
                    count: heading.count,
                    actionTitle: heading.showsSeeAll ? Text(KitWords.seeAll) : nil,
                    actionName: nil,
                    focusesHeadingAfterAction: false,
                    headingFocus: $isHeadingFocused,
                    action: heading.showsSeeAll ? onSeeAll.map { onSeeAll in
                        { ShelfLook.seeAll(events: events, onSeeAll: onSeeAll) }
                    } : nil
                )
                switch shown {
                case .loading:
                    ShelfPlaceholders(columns: columns)
                case .cards:
                    cards(columns, events: events)
                case .empty:
                    if let empty {
                        ContentLine(empty)
                    }
                case .failed:
                    if let failure {
                        failureLine(failure, events: events)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.width
            } action: { width in
                self.width = width
            }
            .logsShowing(ShelfLook.summary(shown, cardCount: items.count), as: ShelfEvents.self)
            .onChange(of: shown) { _, shown in
                if retry.settles(showing: shown) {
                    FailureAnnouncement.announceRetryFailed(in: locale, through: announcer)
                }
            }
        }
    }

    /// The app's `failure` line, with Try Again where the app can load again: a tap is kept until what the shelf shows
    /// settles, and VoiceOver's focus moves to the heading, which stays as the button goes.
    private func failureLine(_ failure: Text, events: ShelfEvents) -> some View {
        ContentLine(failure, onRetry: onRetry.map { onRetry in
            {
                retry.tapped()
                isHeadingFocused = true
                ShelfLook.retry(events: events, onRetry: onRetry)
            }
        })
    }

    /// The app's cards in a row that scrolls sideways and comes to rest with a card at its leading edge: a group named
    /// by the title, holding how many items there are.
    private func cards(_ columns: ShelfColumns, events: ShelfEvents) -> some View {
        let lastID = items.last?.id
        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: columns.spacing) {
                ForEach(items) { item in
                    card(item)
                        .frame(width: columns.cardWidth)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .onScrollPhaseChange { _, phase in
            scroll.step(phase)
        }
        .onScrollTargetVisibilityChange(idType: Data.Element.ID.self, threshold: ShelfLook.visibleShare) { ids in
            let isShown = lastID.map { ids.contains($0) } ?? false
            ShelfLook.lastCard(isShown: isShown, scroll: &scroll, events: events)
        }
        .viewAccessibility(
            ShelfLook.cardsAccessibility(title: title, count: ShelfLook.total(count, itemCount: items.count))
        )
    }
}

/// What stands for a shelf's cards while they load: a ``PlaceholderCard`` for each card that shows and one for the
/// card that peeks, in a row that doesn't scroll, read as one "Loading" element.
private struct ShelfPlaceholders: View {
    let columns: ShelfColumns

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: columns.spacing) {
                ForEach(0..<(columns.whole + 1), id: \.self) { _ in
                    PlaceholderCard(side: columns.cardWidth)
                        .frame(width: columns.cardWidth)
                }
            }
        }
        .scrollDisabled(true)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .skeleton(true)
    }
}

#Preview("Shelf") {
    ThemesPreview {
        Shelf(String("Picks for you"), items: (1...6).map { GalleryItem(id: "pick-\($0)", image: nil) }) { pick in
            Text(verbatim: pick.id)
                .frame(maxWidth: .infinity, minHeight: 120)
                .surface(.card)
        } onSeeAll: {}
        .frame(width: 360)
        Shelf(String("Recently viewed"), items: [GalleryItem](), phase: .loading) { _ in
            EmptyView()
        }
        .frame(width: 360)
        Shelf(
            String("Deals"),
            items: [GalleryItem](),
            phase: .failed,
            failure: Text(verbatim: "These deals didn't load.")
        ) { _ in
            EmptyView()
        } onRetry: {}
        .frame(width: 360)
    }
}
