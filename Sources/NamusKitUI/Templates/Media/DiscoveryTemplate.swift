import NamusKitCore
import SwiftUI

/// A deck of cards people swipe through, one at a time, such as profiles, places or items: the stack takes the
/// screen, its actions float over its bottom, and its filters sit in a bar at the top.
///
/// The app passes the stack of cards, which swipes and moves its cards itself, and the template lays it out edge to
/// edge under the floating actions and draws the ``ContentPhase`` the app gives: a card's placeholder while loading,
/// the app's empty content in place of the stack once there are no cards left, the app's failure content, and while
/// offline the cards it has under a bar that says so. Each other part is a slot the app fills or leaves out:
///
/// - `actions`: the buttons for people who don't swipe, such as a ``SwipeActionBar``, floating over the stack's
///   bottom on their own floating surfaces.
/// - `header`: the deck's filters, such as a ``ChipGroup``, pinned at the top on the theme's bar surface, over the
///   cards at every text size. While there are no cards to show, loading, empty or failed, at accessibility text sizes
///   it leads what shows in their place, the placeholder card or the app's empty or failure content, scrolling with
///   it, so large words never cover it.
/// - `empty` and `failure`: the app's content for no cards left and for a failure, usually an ``EmptyState``.
///
/// ```swift
/// DiscoveryTemplate(phase: deck.phase) {
///     CardStack(deck.cards) { card in ProfileCard(card) }
/// } actions: {
///     SwipeActionBar(actions: [.init(.pass), .init(.like)]) { deck.perform($0) }
/// } header: {
///     FilterChips(deck.filters)
/// } empty: {
///     EmptyState(Text("You've seen everyone nearby"), systemImage: "person.2")
/// }
/// ```
///
/// The template leaves the stack's direction alone: the cards' words follow the language, and the swipes stay as the
/// stack makes them, a swipe to the right the same in every language. It adds no motion: the cards move as the stack
/// moves them.
///
/// VoiceOver reads the template as a container: the filters, the stack, then the actions; give the cards the actions'
/// names as accessibility actions too. The template writes to the log under "ui.discovery-template": at notice when
/// it appears, its phase changes and it goes, and when the stack is emptied, as people go through its last card; at
/// warning when it shows the failure content. Never the cards or the filters.
///
/// Don't use it for cards people browse side by side, which take a ``GridTemplate``.
///
/// - Made of: the template frame, a full-bleed stage with the stack reaching under its floating actions, and a
///   ``SkeletonBlock`` card while loading.
/// - Used by: an app's card decks of profiles, places or items.
public struct DiscoveryTemplate<Stack: View, Actions: View, Header: View, Empty: View, Failure: View>: View {
    private let phase: ContentPhase
    private let stack: Stack
    private let actions: Actions
    private let header: Header
    private let empty: Empty
    private let failure: Failure

    /// Creates a deck.
    ///
    /// - Parameters:
    ///   - phase: What the cards are doing: loaded by default.
    ///   - stack: The stack of cards, which swipes and moves them itself.
    ///   - actions: The buttons for people who don't swipe, floating over the stack's bottom. None by default.
    ///   - header: The deck's filters, pinned at the top over the cards; at accessibility text sizes, while there are
    ///     none, scrolling at the top of what shows in their place. None by default.
    ///   - empty: What shows once there are no cards left. Nothing by default.
    ///   - failure: What shows when the cards failed to load. Nothing by default.
    public init(
        phase: ContentPhase = .loaded,
        @ViewBuilder stack: () -> Stack,
        @ViewBuilder actions: () -> Actions = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.phase = phase
        self.stack = stack()
        self.actions = actions()
        self.header = header()
        self.empty = empty()
        self.failure = failure()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The deck.
    public var body: some View {
        TemplateFrame(
            DiscoveryTemplateEvents.self,
            phase: phase,
            refresh: nil,
            topBarScrollsWithContent: false
        ) { arrangement in
            TemplateStage(contentBleeds: .bottom) {
                EmptyView()
            } content: {
                stack
            } top: {
                EmptyView()
            } bottom: {
                if Actions.self != EmptyView.self {
                    actions
                        .padding(.horizontal, arrangement.margin)
                        .padding(.vertical, theme.spacing.medium)
                }
            }
        } placeholder: { arrangement in
            GeometryReader { proxy in
                SkeletonBlock(.roundedRectangle, width: proxy.size.width, height: proxy.size.height)
            }
            .padding(arrangement.margin)
        } empty: {
            empty
        } failure: {
            failure
        } top: {
            header
        } bottom: {
            EmptyView()
        }
        .onChange(of: phase.kind) { previous, current in
            if DiscoveryTemplateLook.emptied(from: previous, to: current) {
                DiscoveryTemplateEvents(log: log).stackEmptied()
            }
        }
    }
}

/// A deck's rules. Pure value code: it writes nothing to the log.
enum DiscoveryTemplateLook {
    /// Whether going from `previous` to `current` empties the stack: from showing cards, loaded or offline, to none
    /// left. A deck that had nothing to show, loading or failed, isn't emptied by people.
    static func emptied(from previous: ContentPhase.Kind, to current: ContentPhase.Kind) -> Bool {
        current == .empty && [.loaded, .offline].contains(previous)
    }
}

/// What a discovery template writes to the log, under "ui.discovery-template": the entries every template writes,
/// and the stack emptied.
struct DiscoveryTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.discovery-template"

    let log: Log

    /// Events written to `log`, under the discovery template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// People went through the stack's last card: there are none left.
    func stackEmptied() {
        log.notice("stackEmptied")
    }
}
