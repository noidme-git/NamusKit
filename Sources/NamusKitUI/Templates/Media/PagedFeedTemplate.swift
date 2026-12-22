import NamusKitCore
import SwiftUI

/// A feed of full-screen pages people page through upwards, one at a time, such as short videos or photos, each with
/// the app's words and actions over it, and a sheet of what it pins, such as the items a video shows.
///
/// The app passes its items and draws each page, its video or photo, which the template lays edge to edge, one page
/// to the screen, paging as the system pages. A page's video plays by itself only as the system's autoplay gate lets
/// it, as ``SwiftUI/View/autoplaysWhenVisible(_:)`` does: while the page shows, with the device's settings letting it,
/// and never under Reduce Motion or with VoiceOver. Every page starts muted. Over the feed, in the top corner on the
/// trailing side, a pause and a mute button stay put as people page: the pause holds the page's video until they play
/// it again, and the mute turns the sound of every page off or on. Each other part is a slot the app fills or leaves
/// out:
///
/// - `overlay`: the page's words and the app's buttons, such as its caption, a column of Like and Share, and its
///   pinned item, at the page's foot inside the screen's safe area, on the theme's legibility scrim, so they read on
///   any frame.
/// - `sheet`: what an item pins, such as the items a video shows, as a ``SheetTemplate``, which rises over the feed as
///   the app sets `pinnedSheet` to the item, as its pinned item's button does, and stands, looks and closes as the
///   sheet template says.
///
/// ```swift
/// PagedFeedTemplate(clips, position: $current, pinnedSheet: $pinned) { clip in
///     Text(clip.caption)
/// } actions: { clip in
///     [MenuAction(id: "like", "Like") { like(clip) },
///      MenuAction(id: "items", "Items in this video") { pinned = clip.id }]
/// } page: { clip, mayPlay, isMuted in
///     ClipPlayer(clip, plays: mayPlay, isMuted: isMuted)
/// } overlay: { clip in
///     ClipOverlay(clip) { pinned = clip.id }
/// } sheet: { clip in
///     SheetTemplate("Items in this video") {
///         PinnedItems(clip.items)
///     }
/// }
/// ```
///
/// VoiceOver reads each page as one element: the app's label, with the app's actions offered by their names, so give
/// them the names of the overlay's buttons; a three-finger swipe pages. The pause and the mute stay buttons of their
/// own, Pause or Play and Mute or Unmute. The template writes to the log under "ui.paged-feed-template": at notice
/// when it appears and goes; at debug each page it settles on, by its place from 0; at info the pinned sheet opened,
/// by the item's place, and the sound turned off or on. Never an item, its words or its actions. The buttons write
/// their own taps, as an ``IconButton`` does.
///
/// Don't use it for media people swipe through side by side, which take a ``MediaViewer``, or for cards they sort,
/// which take a ``DiscoveryTemplate``.
///
/// - Made of: the template screen; a vertical scroll view paging as the system pages, each page gated by
///   ``SwiftUI/View/autoplaysWhenVisible(_:)``; the app's overlay on a ``SwiftUI/View/legibilityScrim(edge:)``; the
///   playback button's Pause and Play and a Mute ``IconButton``, floating over media; the app's ``SheetTemplate`` in
///   a sheet.
/// - Used by: an app's feeds of short videos and photos.
public struct PagedFeedTemplate<
    Item: Identifiable, Page: View, Overlay: View, Sheet: View
>: View {
    private let items: [Item]
    @Binding private var position: Item.ID?
    @Binding private var pinnedSheet: Item.ID?
    private let label: (Item) -> Text
    private let actions: (Item) -> [MenuAction]
    private let page: (Item, Bool, Bool) -> Page
    private let overlay: (Item) -> Overlay
    private let sheet: (Item) -> Sheet

    /// Creates a feed.
    ///
    /// - Parameters:
    ///   - items: The feed's items, a page each, in order.
    ///   - position: The item whose page shows; nil for the first, before people page. The template sets it as
    ///     people page, and pages to it as the app sets it. The template keeps the page on screen itself, so its
    ///     pause, mute and log follow the page people see even where the app passes a constant.
    ///   - pinnedSheet: The item whose pinned sheet shows; nil while it's closed. Set it to open it.
    ///   - label: What VoiceOver reads of an item's page, such as its caption.
    ///   - actions: The actions an item's page offers VoiceOver by name, such as Like and Share: the overlay's
    ///     buttons. None by default.
    ///   - page: An item's page, its video or photo, given whether its video may play now and whether the sound is
    ///     off: play it only while it may, without sound while it's off.
    ///   - overlay: The page's words and the app's buttons, at its foot.
    ///   - sheet: What an item pins, as a ``SheetTemplate``, shown in a sheet as `pinnedSheet` asks.
    public init(
        _ items: [Item],
        position: Binding<Item.ID?>,
        pinnedSheet: Binding<Item.ID?>,
        label: @escaping (Item) -> Text,
        actions: @escaping (Item) -> [MenuAction] = { (_: Item) in [] },
        @ViewBuilder page: @escaping (_ item: Item, _ mayPlay: Bool, _ isMuted: Bool) -> Page,
        @ViewBuilder overlay: @escaping (Item) -> Overlay,
        @ViewBuilder sheet: @escaping (Item) -> Sheet
    ) {
        self.items = items
        _position = position
        // Only the first: after it, the page on screen and the app's position follow each other as they change.
        _shown = State(initialValue: position.wrappedValue)
        _pinnedSheet = pinnedSheet
        self.label = label
        self.actions = actions
        self.page = page
        self.overlay = overlay
        self.sheet = sheet
    }

    /// The item whose page is on screen, as people paged or the app last set its position: nil for the first. What
    /// the pause, the mute and the log follow, whether or not the app's position follows it.
    @State private var shown: Item.ID?
    /// Whether each page's video may play now, as the autoplay gate and the pause last left it.
    @State private var mayPlay: [Item.ID: Bool] = [:]
    /// Whether the sound is off: on as the feed first shows, for every page.
    @State private var isMuted = true

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The feed.
    public var body: some View {
        let ids = items.map(\.id)
        let current = shown ?? ids.first
        let events = PagedFeedTemplateEvents(log: log)
        TemplateScreen(PagedFeedTemplateEvents.self) { arrangement in
            PagedFeedPages(
                items: items,
                position: $shown,
                mayPlay: $mayPlay,
                isMuted: isMuted,
                margin: arrangement.margin,
                label: label,
                actions: actions,
                page: page,
                overlay: overlay
            )
            .overlay(alignment: .topTrailing) {
                if let current {
                    controls(for: current, events: events)
                        .padding(.horizontal, arrangement.margin)
                        .padding(.vertical, theme.spacing.small)
                }
            }
        }
        .sheet(item: $pinnedSheet.pagedFeedSheet) { opened in
            if let item = items.first(where: { $0.id == opened.id }) {
                sheet(item)
            }
        }
        .onChange(of: position) { _, position in
            // The app's nil asks for the first page, as it does before people page.
            let asked = position ?? ids.first
            if asked != shown {
                shown = asked
            }
        }
        .onChange(of: shown) { _, shown in
            if position != shown {
                position = shown
            }
        }
        .onChange(of: PagedFeedTemplateLook.index(of: shown, in: ids), initial: true) { _, index in
            if let index {
                events.page(index)
            }
        }
        .onChange(of: pinnedSheet) { _, opened in
            if let index = opened.flatMap({ PagedFeedTemplateLook.index(of: $0, in: ids) }) {
                events.pinnedOpened(index)
            }
        }
    }

    /// The pause and the mute, for the page `current`: they stay put as people page.
    private func controls(for current: Item.ID, events: PagedFeedTemplateEvents) -> some View {
        HStack(spacing: theme.spacing.small) {
            PlaybackButton(
                state: PagedFeedTemplateLook.playback(mayPlay: mayPlay[current] ?? false),
                backdrop: .media
            ) {
                mayPlay[current] = true
            } pause: {
                mayPlay[current] = false
            }
            IconButton(
                title: Text(MediaControlsLook.muteName(isMuted: isMuted)),
                systemImage: MediaControlsLook.muteSymbol(isMuted: isMuted),
                style: .floating(over: .media),
                role: nil
            ) {
                isMuted.toggle()
                events.muted(isMuted)
            }
        }
    }
}

extension PagedFeedTemplate where Sheet == EmptyView {
    /// Creates a feed whose items pin nothing.
    ///
    /// - Parameters:
    ///   - items: The feed's items, a page each, in order.
    ///   - position: The item whose page shows; nil for the first, before people page. The template sets it as
    ///     people page, and pages to it as the app sets it.
    ///   - label: What VoiceOver reads of an item's page, such as its caption.
    ///   - actions: The actions an item's page offers VoiceOver by name, such as Like and Share: the overlay's
    ///     buttons. None by default.
    ///   - page: An item's page, its video or photo, given whether its video may play now and whether the sound is
    ///     off: play it only while it may, without sound while it's off.
    ///   - overlay: The page's words and the app's buttons, at its foot.
    public init(
        _ items: [Item],
        position: Binding<Item.ID?>,
        label: @escaping (Item) -> Text,
        actions: @escaping (Item) -> [MenuAction] = { (_: Item) in [] },
        @ViewBuilder page: @escaping (_ item: Item, _ mayPlay: Bool, _ isMuted: Bool) -> Page,
        @ViewBuilder overlay: @escaping (Item) -> Overlay
    ) {
        self.init(
            items,
            position: position,
            pinnedSheet: .constant(nil),
            label: label,
            actions: actions,
            page: page,
            overlay: overlay
        ) { _ in
            EmptyView()
        }
    }
}

/// The feed's pages: one to the screen, edge to edge under the safe areas, in a vertical scroll view that pages as the
/// system pages, each a ``PagedFeedPage``. The scroll view lays its pages under the screen's safe area, so it hands
/// each page that safe area, which its overlay keeps clear of. The page on screen, `position`, is the one mostly in
/// view, as autoplay reads it, however the scroll got there; the scroll view pages to it as it's set.
private struct PagedFeedPages<Item: Identifiable, Page: View, Overlay: View>: View {
    let items: [Item]
    @Binding var position: Item.ID?
    @Binding var mayPlay: [Item.ID: Bool]
    let isMuted: Bool
    let margin: CGFloat
    let label: (Item) -> Text
    let actions: (Item) -> [MenuAction]
    let page: (Item, Bool, Bool) -> Page
    let overlay: (Item) -> Overlay

    var body: some View {
        GeometryReader { proxy in
            let safeArea = proxy.safeAreaInsets
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        PagedFeedPage(
                            mayPlay: $mayPlay[mayPlay: item.id],
                            label: label(item),
                            actions: actions(item),
                            margin: margin,
                            safeArea: safeArea
                        ) {
                            page(item, mayPlay[mayPlay: item.id], isMuted)
                        } overlay: {
                            overlay(item)
                        }
                        .containerRelativeFrame([.horizontal, .vertical])
                        .onScrollVisibilityChange(threshold: AutoplayState.visibleShare) { isMostlyInView in
                            if isMostlyInView, position != item.id {
                                position = item.id
                            }
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $position)
            .scrollIndicators(.hidden)
            .ignoresSafeArea()
        }
    }
}

/// One page of a feed: the app's page edge to edge, gated by autoplay, under the app's overlay at its foot, on the
/// theme's legibility scrim, which reaches the page's edges; one element to VoiceOver, read by the app's label and
/// offering the app's actions by their names.
///
/// The page lies under the screen's safe area, `safeArea`, as the feed's scroll view lays it: the overlay keeps the
/// screen's margin from where the safe area ends, at the sides and at the foot, so a phone held sideways never puts the
/// app's words under its sensor housing or its rounded corners.
struct PagedFeedPage<Page: View, Overlay: View>: View {
    /// Whether the page's video may play now: set by the autoplay gate, and by the feed's pause.
    @Binding var mayPlay: Bool
    let label: Text
    let actions: [MenuAction]
    let margin: CGFloat
    /// The screen's safe area the page lies under.
    let safeArea: EdgeInsets
    @ViewBuilder let page: Page
    @ViewBuilder let overlay: Overlay

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ZStack(alignment: .bottom) {
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            if Overlay.self != EmptyView.self {
                overlay
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, safeArea.leading + margin)
                    .padding(.trailing, safeArea.trailing + margin)
                    .padding(.top, theme.spacing.xLarge)
                    .padding(.bottom, safeArea.bottom + theme.spacing.medium)
                    .legibilityScrim(edge: .bottom)
            }
        }
        .autoplaysWhenVisible($mayPlay)
        .viewAccessibility(PagedFeedTemplateLook.page(label: label, actions: actions)) { (id: String) in
            PagedFeedTemplateLook.run(id, in: actions)
        }
    }
}

/// An item whose pinned sheet shows, as the system sheet takes it.
private struct PagedFeedSheet<ID: Hashable>: Identifiable {
    let id: ID
}

private extension Dictionary where Value == Bool {
    /// Whether the page `key`'s video may play now: no until the autoplay gate or the pause says otherwise.
    subscript(mayPlay key: Key) -> Bool {
        get { self[key] ?? false }
        set { self[key] = newValue }
    }
}

private extension Optional where Wrapped: Hashable {
    /// The item whose pinned sheet shows, as the system sheet takes it: setting it sets the item, nil as it closes.
    var pagedFeedSheet: PagedFeedSheet<Wrapped>? {
        get { map(PagedFeedSheet.init) }
        set { self = newValue?.id }
    }
}

/// A paged feed's rules and what VoiceOver hears of a page: pure value code, which writes nothing to the log.
enum PagedFeedTemplateLook {
    /// The place, from 0, of the page showing at `id` among `ids`: the first before people page, nil in an empty feed
    /// or for an item the feed no longer holds.
    static func index<ID: Hashable>(of id: ID?, in ids: [ID]) -> Int? {
        guard let id else {
            return ids.isEmpty ? nil : 0
        }
        return ids.firstIndex(of: id)
    }

    /// The fixed playback button's state: Pause while the page's video may play, Play while it may not.
    static func playback(mayPlay: Bool) -> PlaybackState {
        mayPlay ? .playing : .paused
    }

    /// What VoiceOver hears of a page: one element, the app's `label`, offering the app's `actions` by their names.
    static func page(label: Text, actions: [MenuAction]) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(label)),
            actions: actions.map { ViewAccessibility.NamedAction(.given($0.title), runs: $0.id) }
        )
    }

    /// Runs the action of `actions` with the identifier `id`, and nothing where the page no longer offers it, so a
    /// page whose actions changed never runs one in place of another.
    @MainActor
    static func run(_ id: String, in actions: [MenuAction]) {
        actions.first { $0.id == id }?.perform()
    }
}

/// What a paged feed writes to the log, under "ui.paged-feed-template": the entries every template writes, each page
/// it settles on, the pinned sheet opened, and the sound turned off or on.
struct PagedFeedTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.paged-feed-template"

    let log: Log

    /// Events written to `log`, under the paged feed's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The feed settled on the page at `index`, from 0.
    func page(_ index: Int) {
        log.debug("page index=\(index)")
    }

    /// The app opened the pinned sheet of the item at `index`, from 0.
    func pinnedOpened(_ index: Int) {
        log.info("pinnedOpened index=\(index)")
    }

    /// A person turned the sound off, `isOn` true, or on again.
    func muted(_ isOn: Bool) {
        log.info("muted isOn=\(isOn)")
    }
}
