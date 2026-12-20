import NamusKitCore
import SwiftUI

/// A deck of cards people swipe through one at a time, such as profiles or items: each way they swipe the top card
/// means what the app gives it, such as left to pass and right to like, and undo brings the last one back.
///
/// The top card follows the finger. Past a quarter of the card's width, or flung fast the same way, a stamp in the
/// theme's heavy type names what letting go will do, "Like" or "Pass", in that action's tone, and the theme's impact
/// haptic plays as it arms; let go there and the card carries on off the deck in the theme's standard motion, or,
/// where motion is reduced, fades where it is. Let go short and it comes back. A way the app gives no meaning, and
/// down, never arms. The directions are physical: right is right in right-to-left languages too, as a thrown card
/// goes. Each card is drawn on the theme's card surface, in its shape, with the next one under it; once none is left,
/// the app's empty view shows. The app's own buttons, such as a ``SwipeActionBar``'s, swipe and undo through the
/// ``CardStackState`` it hands the deck, and the card leaves as it would under a finger. With three or fewer cards
/// left after a swipe, the deck asks the app for more.
///
/// ```swift
/// @State private var deck = CardStackState<Profile.ID>()
///
/// CardStack(profiles, state: deck, directions: [.left: .pass, .right: .like, .up: .highlight]) { swipe in
///     model.record(swipe)
/// } card: { profile in
///     ProfileView(profile)
/// } empty: {
///     Text("You've seen everyone nearby")
/// }
/// ```
///
/// - States: resting, dragging, armed, leaving, coming back; empty; asking for more.
/// - Interactions: drag and let go, or fling; the app's swipes and undos; VoiceOver's actions.
///
/// VoiceOver reads the deck as one element, the top card's own words, with the deck's meanings as its actions by name,
/// "Pass", "Like", "Highlight", then "Undo" while undo can; Voice Control and Full Keyboard Access offer the same, so
/// no one needs the swipe. The element stays as cards leave and come back, so VoiceOver stays on the deck, and after an
/// action by name it announces what it did in the kit's words, as "Like" or "Undo"; an app's own kind, whose words only
/// the app has, isn't announced. The cards behind the top one and those leaving are skipped. A card is the same view
/// from the deck to its way off, so what it holds, such as the page it shows, stays as it was, and a card let go armed
/// keeps its stamp as it leaves. Its stamp's inset comes from ``CardStackTokens``; the cards' surface, corners and
/// shadow from the theme's card.
///
/// It writes to the log under "ui.card-stack": at info each swipe, by its way, its meaning and where it came from, a
/// drag, VoiceOver or the app, and each undo, with the card's identifier redacted; at debug a drag's start, each
/// threshold it crosses and a card come back, and each time it asks the app for more, with how many are left; at
/// notice the deck emptied; and at warning an undo with nothing to bring back. Never what a card shows.
///
/// Don't use it for cards people scroll past or page through without deciding on each: that's a ``Carousel``.
///
/// - Made of: the app's cards on the card `surface(_:)`, a ``SwipeStamp`` on the top one, and a drag.
/// - Used by: an app's decks of profiles or items.
public struct CardStack<Item: Identifiable, Card: View, Empty: View>: View where Item.ID: Sendable {
    private let items: [Item]
    private let state: CardStackState<Item.ID>
    private let directions: [SwipeDirection: SwipeActionBar.Kind]
    private let onSwipe: (CardSwipe<Item.ID>) -> Void
    private let onUndo: (CardSwipe<Item.ID>) -> Void
    private let onNeedsMore: (() -> Void)?
    private let card: (Item) -> Card
    private let empty: Empty

    /// Creates a deck of `items`.
    ///
    /// - Parameters:
    ///   - items: The cards, top first; the ones swiped off stay off, until undone or the state's reset. The app may
    ///     take a card out once it's told of its swipe: the card still leaves as the deck drew it, but an undo shows it
    ///     again only where the app puts it back, such as in `onUndo`.
    ///   - state: The cards swiped off, and the app's swipes and undos.
    ///   - directions: What each way means, such as `[.left: .pass, .right: .like]`; a way left out doesn't swipe.
    ///   - onSwipe: What a swipe does, told which card, which way and what it means.
    ///   - onUndo: What an undo does, told the swipe it took back; nothing by default.
    ///   - onNeedsMore: What three or fewer cards left after a swipe do, such as loading the next page; nil, the
    ///     default, where the app gives every card at once.
    ///   - card: A card's content, drawn on the theme's card surface.
    ///   - empty: What shows once no card is left.
    public init(
        _ items: [Item],
        state: CardStackState<Item.ID>,
        directions: [SwipeDirection: SwipeActionBar.Kind],
        onSwipe: @escaping (CardSwipe<Item.ID>) -> Void,
        onUndo: @escaping (CardSwipe<Item.ID>) -> Void = { _ in },
        onNeedsMore: (() -> Void)? = nil,
        @ViewBuilder card: @escaping (Item) -> Card,
        @ViewBuilder empty: () -> Empty
    ) {
        self.items = items
        self.state = state
        self.directions = directions
        self.onSwipe = onSwipe
        self.onUndo = onUndo
        self.onNeedsMore = onNeedsMore
        self.card = card
        self.empty = empty()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.announcer) private var announcer
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    @State private var size = CGSize.zero
    @State private var departures: [CardDeparture<Item>] = []
    @State private var departureCount = 0

    /// The deck. It holds what changes as cards leave and come back; each card holds its own drag, so a drag's frames
    /// draw that card alone.
    public var body: some View {
        let visible = CardStackLook.visible(items, hiding: state.hiddenIDs)
        let metrics = CardStackMetrics(theme.components.cardStack, in: theme)
        let deck = CardStackLook.deckAccessibility(
            directions: directions,
            hasCard: !visible.isEmpty,
            canUndo: state.canUndo
        )
        ZStack {
            if visible.isEmpty {
                empty
            }
            // One element whichever card is on top, so VoiceOver stays on the deck as cards leave and come back.
            ZStack {
                ForEach(CardStackLook.drawn(visible, leaving: departures)) { drawn in
                    DeckCard(
                        place: drawn.place,
                        size: size,
                        directions: directions,
                        stampPadding: metrics.stampPadding
                    ) { direction, start, stamp in
                        swipeTop(direction, source: .gesture, from: start, stamp: stamp)
                    } onGone: { id in
                        departures.removeAll { $0.id == id }
                    } content: {
                        framed(card(drawn.item))
                    }
                }
            }
            .viewAccessibility(deck) { (action: CardStackAction) in
                switch action {
                case .swipe(let direction): swipeTop(direction, source: .accessibility)
                case .undo: undo(source: .accessibility)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onChange(of: state.requests) { _, requests in
            guard !requests.isEmpty else { return }
            for request in state.takeRequests() {
                apply(request.action)
            }
        }
        .onChange(of: state.hiddenIDs) { _, hidden in
            // A card back on the deck, by undo or a reset, stops leaving.
            departures.removeAll { !hidden.contains($0.item.id) }
        }
    }

    private var events: CardStackEvents {
        CardStackEvents(log: log)
    }

    /// A card's content on the theme's card surface, in its shape, as large as the deck.
    private func framed(_ content: Card) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(theme.corners.shape(for: .card))
            .surface(.card)
    }

    /// Does what the app asked.
    private func apply(_ action: CardStackRequest.Action) {
        switch action {
        case .swipe(let direction):
            swipeTop(direction, source: .app)
        case .perform(let kind):
            if let direction = CardStackLook.direction(of: kind, in: directions) {
                swipeTop(direction, source: .app)
            }
        case .undo:
            undo(source: .app)
        }
    }

    /// Swipes the top card `direction`, asked for from `source`, leaving from `start` with the `stamp` a drag let go
    /// with; nothing where there's no card or the way has no meaning. The card leaves as the deck drew it, whatever the
    /// app's items are by the time it's gone.
    private func swipeTop(
        _ direction: SwipeDirection,
        source: CardStackSource,
        from start: CGSize = .zero,
        stamp: CardStamp? = nil
    ) {
        let visible = CardStackLook.visible(items, hiding: state.hiddenIDs)
        guard let top = visible.first, let kind = directions[direction] else { return }
        handlers.commit(
            CardSwipe(id: top.id, direction: direction, kind: kind),
            source: source,
            remaining: visible.count - 1,
            state: state,
            events: events
        )
        departureCount += 1
        let flight = CardFlight(id: departureCount, direction: direction, start: start, stamp: stamp)
        // A card swiped again before its first way off was over leaves once, the latest way.
        departures.removeAll { $0.item.id == top.id }
        departures.append(CardDeparture(item: top, flight: flight))
        if source == .accessibility {
            announce(kind)
        }
    }

    /// What the deck tells the app.
    private var handlers: CardStackHandlers<Item.ID> {
        CardStackHandlers(onSwipe: onSwipe, onUndo: onUndo, onNeedsMore: onNeedsMore)
    }

    /// Brings the last card back on top, where undo can, asked for from `source`.
    private func undo(source: CardStackSource) {
        guard handlers.undo(state: state, events: events) != nil else { return }
        if source == .accessibility {
            announce(.undo)
        }
    }

    /// Tells VoiceOver what an action by name did, in the kit's words for `kind`, as the deck it stays on shows the
    /// next card. An app's own kind isn't announced: only the app has its words.
    private func announce(_ kind: SwipeActionBar.Kind) {
        guard let words = SwipeActionBarLook.words(of: kind) else { return }
        announcer.announce(SpokenTitle.resource(words).resolved(in: locale))
    }
}

/// A card of the deck, where the deck draws it: under the top one, still; on top, following the finger, with the stamp
/// of what letting go does; or leaving, carried on from where it was let go in the theme's standard motion, or faded
/// where it is where motion is reduced, with the stamp it was let go with, until it's gone. It's the same view from the
/// deck to its way off, so what the card holds, such as the page it shows or a picture loading, stays as it was.
/// VoiceOver reads the top card as the deck's element and skips the others; touch reaches only the top card.
private struct DeckCard<Content: View>: View {
    let place: CardPlace
    let size: CGSize
    let directions: [SwipeDirection: SwipeActionBar.Kind]
    let stampPadding: CGFloat
    /// Runs as a drag lets the top card go a way, from where it was, with the stamp it showed.
    let onRelease: (SwipeDirection, CGSize, CardStamp?) -> Void
    /// Runs once a leaving card is gone, with its flight's number.
    let onGone: (Int) -> Void
    @ViewBuilder let content: Content

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @EnvironmentLog private var log
    @State private var drag = CardDrag()
    @State private var isGone = false
    /// Whether a drag is in progress: it turns false whenever a drag ends, also where the system cancelled it and
    /// `onEnded` never runs.
    @GestureState private var isDragging = false

    var body: some View {
        let threshold = CardStackMetrics.threshold(width: size.width)
        let isTop = place == .top
        let stamp = CardStackLook.stamp(place, drag: drag, threshold: threshold, directions: directions)
        let stampSide = CardStackLook.stampAlignment(for: stamp?.direction ?? .right, layoutDirection: layoutDirection)
        content
            .overlay(alignment: stampSide) {
                if let stamp {
                    SwipeStamp(
                        SwipeActionBarLook.title(of: stamp.kind),
                        tone: CardStackLook.stampTone(of: stamp.kind),
                        progress: stamp.progress
                    )
                    .padding(stampPadding)
                }
            }
            .offset(CardStackLook.offset(of: offset, layoutDirection: layoutDirection))
            .opacity(opacity)
            .gesture(dragGesture(threshold: threshold), isEnabled: isTop)
            .allowsHitTesting(isTop)
            .haptic(.impact, trigger: isTop && drag.isArmed) { _, isArmed in isArmed }
            .viewAccessibility(CardStackLook.cardAccessibility(place))
            .onChange(of: place.flight?.id, initial: true) { _, id in
                fly(id)
            }
            .onChange(of: isDragging) { _, isDragging in
                // A drag the system cancelled ends without `onEnded`: the card comes back, and nothing is swiped.
                guard !isDragging, drag.phase != .idle else { return }
                events.returned()
                withAnimation(theme.motion.animation(.standard)) { drag = CardDrag() }
            }
    }

    private var events: CardStackEvents {
        CardStackEvents(log: log)
    }

    /// Where the card is, as the screen measures it: with the finger on top, at rest under it, and on its way off.
    private var offset: CGSize {
        switch place {
        case .behind: .zero
        case .top: drag.translation
        case .leaving(let flight): isGone ? end(of: flight).offset : flight.start
        }
    }

    /// How opaque the card is: wholly, until a card that fades has gone.
    private var opacity: Double {
        guard case .leaving(let flight) = place, isGone else { return 1 }
        return end(of: flight).opacity
    }

    /// Where `flight` ends on the deck.
    private func end(of flight: CardFlight) -> CardDepartureEnd {
        CardStackLook.departure(flight.direction, from: flight.start, size: size, fades: theme.motion.fadesTransitions)
    }

    /// Sends the card on the flight numbered `id`, from where it was let go to its end, then tells the deck it's gone;
    /// with no flight, as after an undo, it's back at rest.
    private func fly(_ id: Int?) {
        drag = CardDrag()
        isGone = false
        guard let id else { return }
        withAnimation(theme.motion.animation(.standard)) { isGone = true } completion: { onGone(id) }
    }

    /// The drag that moves the top card with the finger, as the screen measures it, and swipes it or brings it back
    /// when let go.
    private func dragGesture(threshold: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: HitArea.dragDistance, coordinateSpace: .global)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                let ways = Set(directions.keys)
                let next = drag.changed(translation: value.translation, threshold: threshold, directions: ways)
                CardStackLook.writeChange(from: drag, to: next, events: events)
                drag = next
            }
            .onEnded { value in
                let ended = drag
                let direction = CardStackLook.release(
                    ended,
                    predictedEnd: value.predictedEndTranslation,
                    threshold: threshold,
                    events: events
                )
                guard let direction else {
                    withAnimation(theme.motion.animation(.standard)) { drag = CardDrag() }
                    return
                }
                // The stamp it showed as it was let go stays on it as it leaves.
                let stamp = CardStackLook.stamp(.top, drag: ended, threshold: threshold, directions: directions)
                drag = CardDrag()
                onRelease(direction, ended.translation, stamp)
            }
    }
}

#Preview("Card stack") {
    @Previewable @State var deck = CardStackState<String>()
    let cards = ["Hiking", "Jazz", "Cooking"].map { CardStackPreviewItem(id: $0) }
    ThemesPreview {
        CardStack(cards, state: deck, directions: [.left: .pass, .right: .like, .up: .highlight]) { _ in
        } card: { item in
            Text(verbatim: item.id)
                .textRole(.title)
        } empty: {
            Text(verbatim: "No more")
        }
        .frame(width: 280, height: 360)
    }
}

/// A card of the preview's deck.
private struct CardStackPreviewItem: Identifiable {
    let id: String
}
