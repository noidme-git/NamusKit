import NamusKitCore
import SwiftUI

/// A conversation: the app's items in a timeline that opens at the newest, or at the first unread, and keeps to the
/// newest as items arrive while people are there; the app's composer under it, its banners over it, and the person
/// or group in the navigation bar.
///
/// The template knows the items only by their identity, `ItemID`, oldest first, and draws each through the app's
/// `item`, which builds it from the app's own data. Each other part is a slot the app fills or leaves out:
///
/// - `footer`: what follows the newest item, such as a ``TypingIndicator``.
/// - `header`: the person or group, in the middle of the navigation bar.
/// - `banners`: notices pinned over the timeline, such as ``Banner``s, which the template draws as bars across the
///   screen under the navigation bar, as it draws the offline bar.
/// - `backdrop`: the conversation's wallpaper, behind the timeline and its bars in every phase, loading, empty and
///   failed too, in place of the theme's background, which shows where it's left out.
/// - `composer`: where people write, pinned at the bottom.
/// - `selectionBar`: what people do with the items they select, such as an ``ActionBar``, in the composer's place
///   while `isSelecting`.
/// - `jump`: a button back to the newest, such as a ``JumpButton``, shown only while people are away from it; it's
///   given the scroll there.
/// - `empty` and `failure`: the app's content for no items and for a failure, usually an ``EmptyState``.
///
/// ```swift
/// ConversationTemplate(items: chat.messageIDs, unread: chat.firstUnreadID, phase: chat.phase) { id, proxy in
///     MessageRow(chat.message(id)) { quoted in proxy.scroll(to: quoted) }
/// } banners: {
///     if chat.isStranger { Banner("Not in your contacts", systemImage: "person.fill.questionmark") }
/// } composer: {
///     MessageField(chat.draft)
/// } jump: { scrollToNewest in
///     JumpButton(newCount: chat.newSinceAway) { scrollToNewest() }
/// }
/// ```
///
/// The timeline works out where it opens once, as it first shows the items: at `unread` where the items hold it,
/// else at the newest. While the conversation loads, it waits for the items. Where a screen shows another conversation
/// in the same template, give the template that conversation's identity, as with `.id(chat.id)`, so its timeline
/// opens anew rather than keeping where people were in the last one.
///
/// Older items load at the top without moving what people read: given `loadOlder`, the template asks for more as the
/// top comes into view, and again while the top is still in view once the conversation holds more items than it did as
/// the request began, as a short conversation leaves it. Items that arrive at the newest end count too: while the top
/// is in view, a new item makes the template ask again, so the app's `loadOlder` must cope with being called again
/// after it found nothing. Where the conversation holds no more, the template waits until the top comes into view
/// again, and an item that arrives while a request runs doesn't cancel it. A scroll dismisses the keyboard as it goes.
/// The ``ConversationProxy`` each item gets scrolls to the newest, the first unread or any item, with the theme's
/// standard motion. The template leaves the items' direction alone: each item lines itself up.
///
/// VoiceOver reads the template as a container: the banners, the items oldest first, then the composer. The template
/// writes to the log under "ui.conversation-template": at notice when it appears, its phase changes and it goes; at
/// debug when people leave the newest and come back to it, and when it asks for older items; at info for each jump,
/// by its target; at warning when it shows the failure content. Never the items or their identity.
///
/// - Made of: the template frame, which draws the banners as bars and the backdrop, a lazy timeline anchored at its
///   foot, ``SkeletonBlock``s while loading, and the standard motion for the jump button.
/// - Used by: an app's conversations, one to one and in groups.
public struct ConversationTemplate<
    ItemID: Hashable & Sendable, Item: View, Footer: View, Header: View, Banners: View, Backdrop: View,
    Composer: View, SelectionBar: View, Jump: View, Empty: View, Failure: View
>: View {
    private let items: [ItemID]
    private let unread: ItemID?
    private let phase: ContentPhase
    private let isSelecting: Bool
    private let loadOlder: (@MainActor () async -> Void)?
    private let item: (ItemID, ConversationProxy<ItemID>) -> Item
    private let footer: Footer
    private let header: Header
    private let banners: Banners
    private let backdrop: Backdrop
    private let composer: Composer
    private let selectionBar: SelectionBar
    private let jump: (ConversationScrollToNewest) -> Jump
    private let empty: Empty
    private let failure: Failure

    /// A conversation of `items`, oldest first, each drawn by `item`.
    ///
    /// - Parameters:
    ///   - items: The items' identities, oldest first.
    ///   - unread: The first item people haven't read, where the timeline opens; nil to open at the newest. Read once,
    ///     as the timeline first shows its items.
    ///   - phase: What the items are doing.
    ///   - isSelecting: Whether people are selecting items: the selection bar takes the composer's place.
    ///   - loadOlder: Loads the items before the oldest; nil where there are none. Called again after it found nothing
    ///     where items arrive while the top is in view.
    ///   - item: One item, given its identity and the proxy that scrolls the timeline.
    ///   - footer: What follows the newest item.
    ///   - header: The person or group, in the navigation bar.
    ///   - banners: Notices pinned over the timeline, drawn as bars.
    ///   - backdrop: The wallpaper behind the conversation, in place of the theme's background.
    ///   - composer: Where people write.
    ///   - selectionBar: What people do with the items they select.
    ///   - jump: A button back to the newest, given the scroll there.
    ///   - empty: The app's content for no items.
    ///   - failure: The app's content for a failure.
    public init(
        items: [ItemID],
        unread: ItemID? = nil,
        phase: ContentPhase = .loaded,
        isSelecting: Bool = false,
        loadOlder: (@MainActor () async -> Void)? = nil,
        @ViewBuilder item: @escaping (ItemID, ConversationProxy<ItemID>) -> Item,
        @ViewBuilder footer: () -> Footer = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder banners: () -> Banners = { EmptyView() },
        @ViewBuilder backdrop: () -> Backdrop = { EmptyView() },
        @ViewBuilder composer: () -> Composer = { EmptyView() },
        @ViewBuilder selectionBar: () -> SelectionBar = { EmptyView() },
        @ViewBuilder jump: @escaping (ConversationScrollToNewest) -> Jump = { _ in EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.items = items
        self.unread = unread
        self.phase = phase
        self.isSelecting = isSelecting
        self.loadOlder = loadOlder
        self.item = item
        self.footer = footer()
        self.header = header()
        self.banners = banners()
        self.backdrop = backdrop()
        self.composer = composer()
        self.selectionBar = selectionBar()
        self.jump = jump
        self.empty = empty()
        self.failure = failure()
    }

    /// The conversation.
    public var body: some View {
        TemplateFrame(
            ConversationTemplateEvents.self,
            phase: phase,
            refresh: nil
        ) { arrangement in
            ConversationTimeline(
                items: items,
                unread: unread,
                loadOlder: loadOlder,
                margin: arrangement.margin,
                item: item,
                footer: footer,
                jump: jump
            )
        } placeholder: { arrangement in
            ConversationTemplatePlaceholder(inset: arrangement.margin)
        } empty: {
            empty
        } failure: {
            failure
        } top: {
            EmptyView()
        } bottom: {
            if isSelecting {
                selectionBar
            } else {
                composer
            }
        } banners: {
            banners
        } backdrop: {
            backdrop
        }
        .toolbar {
            if Header.self != EmptyView.self {
                ToolbarItem(placement: .principal) {
                    header
                }
            }
        }
    }
}

/// A conversation's timeline: the items oldest first, the request for older ones at the top, and the footer, anchored
/// at the newest, with the jump button over the foot while people are away from it.
///
/// The frame builds it only where it draws the content, loaded or offline, so where it opens is worked out from the
/// items and the first unread it's first given there, never from a screen still loading. It keeps where people are,
/// whether they're at the newest and its requests for older items for as long as it shows; given another
/// conversation's items, the template is given another identity by the app, so the timeline opens anew.
private struct ConversationTimeline<ItemID: Hashable & Sendable, Item: View, Footer: View, Jump: View>: View {
    private let items: [ItemID]
    private let unread: ItemID?
    private let loadOlder: (@MainActor () async -> Void)?
    private let margin: CGFloat
    private let item: (ItemID, ConversationProxy<ItemID>) -> Item
    private let footer: Footer
    private let jump: (ConversationScrollToNewest) -> Jump

    @State private var position: ScrollPosition
    @State private var isAtNewest: Bool
    @State private var pager = TemplatePager()

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// A timeline of `items`, opening at `unread` where it holds it, else at the newest.
    init(
        items: [ItemID],
        unread: ItemID?,
        loadOlder: (@MainActor () async -> Void)?,
        margin: CGFloat,
        item: @escaping (ItemID, ConversationProxy<ItemID>) -> Item,
        footer: Footer,
        jump: @escaping (ConversationScrollToNewest) -> Jump
    ) {
        self.items = items
        self.unread = unread
        self.loadOlder = loadOlder
        self.margin = margin
        self.item = item
        self.footer = footer
        self.jump = jump
        // Read once: SwiftUI keeps the state it first gets for as long as the timeline shows.
        let opening = ConversationTemplateLook.opening(unread: unread, in: items)
        _position = State(initialValue: opening)
        _isAtNewest = State(initialValue: opening.edge == .bottom)
    }

    var body: some View {
        let events = ConversationTemplateEvents(log: log)
        timeline(proxy: makeProxy(events: events), events: events)
    }

    /// The items oldest first, the request for older ones at the top, and the footer, anchored at the newest; with
    /// the jump button over the foot while people are away from it.
    private func timeline(proxy: ConversationProxy<ItemID>, events: ConversationTemplateEvents) -> some View {
        ScrollView {
            itemStack(proxy: proxy)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            // The bounds, inside the insets: the visible rect reaches under the composer.
            ConversationTemplateLook.isAtNewest(
                shownBottom: geometry.bounds.maxY,
                contentHeight: geometry.contentSize.height,
                tolerance: theme.spacing.large
            )
        } action: { _, isNowAtNewest in
            guard isNowAtNewest != isAtNewest else { return }
            isAtNewest = isNowAtNewest
            events.keptToNewest(isOn: isNowAtNewest)
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.containerSize.height
        } action: { _, _ in
            // The keyboard or a bar changed the room: the newest stays in view where people were at it.
            if isAtNewest {
                position.scrollTo(edge: .bottom)
            }
        }
        .onChange(of: items.last) {
            if isAtNewest {
                withAnimation(theme.motion.animation(.standard)) {
                    position.scrollTo(edge: .bottom)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                if !isAtNewest, Jump.self != EmptyView.self {
                    jump(ConversationScrollToNewest { proxy.scrollToNewest() })
                        .padding(margin)
                        .motionTransition(.opacity)
                }
            }
            .motion(.standard, value: isAtNewest)
        }
    }

    /// The request for older items, while there are any, the items oldest first, and the footer, each item a place
    /// the timeline can scroll to.
    private func itemStack(proxy: ConversationProxy<ItemID>) -> some View {
        LazyVStack(spacing: 0) {
            if let loadOlder {
                TemplateLoadMore<ConversationTemplateEvents>(pager: pager, count: items.count, loadMore: loadOlder)
            }
            ForEach(items, id: \.self) { id in
                item(id, proxy)
            }
            footer
        }
        .scrollTargetLayout()
        .padding(.horizontal, margin)
    }

    /// The proxy the items and the jump button act through: each jump writes its target and scrolls there with the
    /// standard motion, where the timeline holds it.
    private func makeProxy(events: ConversationTemplateEvents) -> ConversationProxy<ItemID> {
        let position = $position
        let animation = theme.motion.animation(.standard)
        return ConversationProxy(isAtNewest: isAtNewest) { [items, unread] jump in
            guard let destination = ConversationTemplateLook.destination(of: jump, in: items, unread: unread) else {
                return
            }
            events.jumped(target: jump.target)
            withAnimation(animation) {
                position.wrappedValue.scrollTo(id: destination, anchor: jump.anchor)
            }
        }
    }
}

/// What a conversation's items and jump button act with: whether the newest item is in view, and scrolling to the
/// newest, the first unread or any item.
///
/// The template gives one to each item and to the jump button as it draws them, so an item can take people to the
/// item it quotes.
@MainActor
public struct ConversationProxy<ItemID: Hashable & Sendable> {
    private let perform: @MainActor (ConversationJump<ItemID>) -> Void

    /// Whether the newest item is in view.
    public let isAtNewest: Bool

    /// A proxy that jumps through `perform`.
    init(isAtNewest: Bool, perform: @escaping @MainActor (ConversationJump<ItemID>) -> Void) {
        self.isAtNewest = isAtNewest
        self.perform = perform
    }

    /// Scrolls to the newest item.
    public func scrollToNewest() {
        perform(.newest)
    }

    /// Scrolls to the first unread item, where the template was given one the timeline holds.
    public func scrollToUnread() {
        perform(.unread)
    }

    /// Scrolls to `item`, where the timeline holds it.
    public func scroll(to item: ItemID) {
        perform(.item(item))
    }
}

/// Takes a conversation's timeline back to its newest item: what the template gives its jump button to call.
@MainActor
public struct ConversationScrollToNewest {
    private let action: @MainActor () -> Void

    /// An action that runs `action`.
    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    /// Scrolls to the newest item, with the theme's standard motion.
    public func callAsFunction() {
        action()
    }
}

/// Bubbles of blocks on alternate sides, gathered at the foot as a conversation's items are, while it loads.
private struct ConversationTemplatePlaceholder: View {
    let inset: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.medium) {
            ForEach(0..<ConversationTemplateLook.placeholderItems, id: \.self) { index in
                HStack(spacing: 0) {
                    if ConversationTemplateLook.placeholderIsTrailing(index) {
                        Spacer(minLength: 0)
                            .frame(maxWidth: .infinity)
                    }
                    SkeletonBlock()
                    if !ConversationTemplateLook.placeholderIsTrailing(index) {
                        Spacer(minLength: 0)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(inset)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}
