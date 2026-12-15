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
/// VoiceOver reads the top card as one element, the card's own words, with the deck's meanings as its actions by name,
/// "Pass", "Like", "Highlight", then "Undo" while undo can; Voice Control and Full Keyboard Access offer the same, so
/// no one needs the swipe. The cards behind it are skipped until they're on top. Its stamp's inset comes from
/// ``CardStackTokens``; the cards' surface, corners and shadow from the theme's card.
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
    ///   - items: The cards, top first; the ones swiped off stay off, until undone or the state's reset.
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
    @Environment(\.layoutDirection) private var layoutDirection
    @EnvironmentLog private var log
    @State private var size = CGSize.zero
    @State private var drag = CardDrag()
    @State private var departures: [CardDeparture] = []
    @State private var departureCount = 0
    /// Whether a drag is in progress: it turns false whenever a drag ends, also where the system cancelled it and
    /// `onEnded` never runs.
    @GestureState private var isDragging = false

    /// The deck.
    public var body: some View {
        let visible = CardStackLook.visible(items, hiding: state.hiddenIDs)
        let metrics = CardStackMetrics(theme.components.cardStack, in: theme)
        let threshold = CardStackMetrics.threshold(width: size.width)
        ZStack {
            if visible.isEmpty {
                empty
            }
            // The card under the top one first, so the top one draws over it; no others are drawn.
            ForEach(Array(visible.prefix(2).enumerated().reversed()), id: \.element.id) { index, item in
                deckCard(item, isTop: index == 0, metrics: metrics, threshold: threshold)
            }
            ForEach(departures) { departure in
                if let item = items.first(where: { AnyHashable($0.id) == departure.cardID }) {
                    DepartingCard(departure: departure, size: size) {
                        framed(card(item))
                    } onGone: {
                        departures.removeAll { $0.id == departure.id }
                    }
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

    /// A card of the deck: the top one moves with the drag, shows the stamp and takes the deck's actions; the one
    /// under it waits, skipped by VoiceOver and touch.
    private func deckCard(_ item: Item, isTop: Bool, metrics: CardStackMetrics, threshold: CGFloat) -> some View {
        let direction = isTop ? drag.direction : nil
        let kind = direction.flatMap { directions[$0] }
        let accessibility = isTop
            ? CardStackLook.topAccessibility(directions: directions, canUndo: state.canUndo)
            : CardStackLook.behindAccessibility
        return framed(card(item))
            .overlay(alignment: stampAlignment(direction)) {
                if let kind {
                    SwipeStamp(
                        SwipeActionBarLook.title(of: kind),
                        tone: CardStackLook.stampTone(of: kind),
                        progress: drag.progress(threshold: threshold)
                    )
                    .padding(metrics.stampPadding)
                }
            }
            .offset(isTop ? CardStackLook.offset(of: drag.translation, layoutDirection: layoutDirection) : .zero)
            .gesture(dragGesture(threshold: threshold), isEnabled: isTop)
            .allowsHitTesting(isTop)
            .haptic(.impact, trigger: isTop && drag.isArmed) { _, isArmed in isArmed }
            .viewAccessibility(accessibility) { (action: CardStackAction) in
                switch action {
                case .swipe(let direction): swipeTop(direction, source: .accessibility)
                case .undo: undo()
                }
            }
    }

    /// A card's content on the theme's card surface, in its shape, as large as the deck.
    private func framed(_ content: Card) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(theme.corners.shape(for: .card))
            .surface(.card)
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
                drag = CardDrag()
                swipeTop(direction, source: .gesture, from: ended.translation)
            }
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
            undo()
        }
    }

    /// Swipes the top card `direction`, asked for from `source`, leaving from `start`; nothing where there's no card
    /// or the way has no meaning.
    private func swipeTop(_ direction: SwipeDirection, source: CardStackSource, from start: CGSize = .zero) {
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
        departures.append(
            CardDeparture(id: departureCount, cardID: AnyHashable(top.id), direction: direction, start: start)
        )
    }

    /// What the deck tells the app.
    private var handlers: CardStackHandlers<Item.ID> {
        CardStackHandlers(onSwipe: onSwipe, onUndo: onUndo, onNeedsMore: onNeedsMore)
    }

    /// Where the stamp of a drag going `direction` sits: on the side the drag uncovers.
    private func stampAlignment(_ direction: SwipeDirection?) -> Alignment {
        CardStackLook.stampAlignment(for: direction ?? .right, layoutDirection: layoutDirection)
    }

    /// Brings the last card back on top, where undo can.
    private func undo() {
        guard let swipe = handlers.undo(state: state, events: events) else { return }
        departures.removeAll { $0.cardID == AnyHashable(swipe.id) }
    }
}

/// A card leaving the deck: it carries on from where it was let go to its end in the theme's standard motion, or
/// fades where motion is reduced, then tells the deck it's gone. VoiceOver and touch pass through it.
private struct DepartingCard<Content: View>: View {
    let departure: CardDeparture
    let size: CGSize
    @ViewBuilder let content: Content
    let onGone: () -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var isGone = false

    var body: some View {
        let end = CardStackLook.departure(
            departure.direction,
            from: departure.start,
            size: size,
            fades: theme.motion.fadesTransitions
        )
        content
            .offset(CardStackLook.offset(of: isGone ? end.offset : departure.start, layoutDirection: layoutDirection))
            .opacity(isGone ? end.opacity : 1)
            .allowsHitTesting(false)
            .viewAccessibility(.hidden)
            .onAppear {
                withAnimation(theme.motion.animation(.standard)) { isGone = true } completion: { onGone() }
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .surface(.card)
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
