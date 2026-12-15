import NamusKitCore
import SwiftUI

/// What a deck shows of its cards, where its drag moves the top one and how a card leaves, what VoiceOver gets of it,
/// and what a swipe and an undo do.
///
/// Pure value code but ``commit(_:source:remaining:state:events:onSwipe:onNeedsMore:)``, ``undo(state:events:onUndo:)``
/// and ``writeChange(from:to:events:)``, which write to the log.
enum CardStackLook {
    /// The cards still on the deck, top first: the app's, less the ones swiped off.
    static func visible<Item: Identifiable>(_ items: [Item], hiding hidden: Set<Item.ID>) -> [Item] {
        items.filter { !hidden.contains($0.id) }
    }

    /// The way the deck gives `kind`, among `directions`, in the order left, right, up; nil where it gives none.
    static func direction(
        of kind: SwipeActionBar.Kind,
        in directions: [SwipeDirection: SwipeActionBar.Kind]
    ) -> SwipeDirection? {
        SwipeDirection.allCases.first { directions[$0] == kind }
    }

    /// `translation`, as the screen measures a finger, as `offset(_:)` takes it: toward the trailing edge, which is the
    /// left in right-to-left languages. So the card follows the finger the same way in every language.
    static func offset(of translation: CGSize, layoutDirection: LayoutDirection) -> CGSize {
        let width = layoutDirection == .rightToLeft ? -translation.width : translation.width
        return CGSize(width: width, height: translation.height)
    }

    /// Where a stamp shows on the card a drag in `direction` moves: on the side the drag uncovers, as the screen shows
    /// it, so a like's stamp is at the card's left, a pass's at its right, and a swipe up's at its foot.
    static func stampAlignment(for direction: SwipeDirection, layoutDirection: LayoutDirection) -> Alignment {
        let leftToRight = layoutDirection == .leftToRight
        return switch direction {
        case .right: leftToRight ? .topLeading : .topTrailing
        case .left: leftToRight ? .topTrailing : .topLeading
        case .up: .bottom
        }
    }

    /// The tone a stamp of `kind` takes: success for a like, danger for a pass, and the bar's tone for the rest, or
    /// the accent where it has none.
    static func stampTone(of kind: SwipeActionBar.Kind) -> Tone {
        switch kind {
        case .like: .success
        case .pass: .danger
        default: SwipeActionBarLook.tone(of: kind) ?? .accent
        }
    }

    /// Where a card leaving in `direction` from `start`, as the screen measures it, ends on a deck of `size`: carried
    /// on off the deck that way, or, where motion `fades`, where it is, faded out.
    static func departure(
        _ direction: SwipeDirection,
        from start: CGSize,
        size: CGSize,
        fades: Bool
    ) -> CardDeparture.End {
        guard !fades else { return CardDeparture.End(offset: start, opacity: 0) }
        let reach = CardStackMetrics.departureReach
        let offset = switch direction {
        case .left: CGSize(width: -size.width * reach, height: start.height)
        case .right: CGSize(width: size.width * reach, height: start.height)
        case .up: CGSize(width: start.width, height: -size.height * reach)
        }
        return CardDeparture.End(offset: offset, opacity: 1)
    }

    /// What VoiceOver hears of the top card: the card read as one element, with the deck's meanings as actions by
    /// name, "Pass", "Like", "Highlight", in the order left, right, up, then "Undo" while it can.
    static func topAccessibility(
        directions: [SwipeDirection: SwipeActionBar.Kind],
        canUndo: Bool
    ) -> ViewAccessibility {
        var actions = SwipeDirection.allCases.compactMap { direction in
            directions[direction].map { kind in
                ViewAccessibility.NamedAction(
                    .given(SwipeActionBarLook.title(of: kind)),
                    runs: CardStackAction.swipe(direction)
                )
            }
        }
        if canUndo {
            let undo = SwipeActionBarLook.title(of: .undo)
            actions.append(ViewAccessibility.NamedAction(.given(undo), runs: CardStackAction.undo))
        }
        return ViewAccessibility(element: .combined, actions: actions)
    }

    /// What VoiceOver hears of a card behind the top one: nothing, until it's on top.
    static let behindAccessibility = ViewAccessibility.hidden

    /// Writes what a drag's move from `old` to `new` started: the drag itself, and each direction it armed.
    static func writeChange(from old: CardDrag, to new: CardDrag, events: CardStackEvents) {
        if old.phase == .idle, new.phase != .idle {
            events.dragBegan()
        }
        if case .armed(let direction) = new.phase, new.phase != old.phase {
            events.thresholdCrossed(direction)
        }
    }

    /// Where a drag let go with its finger heading for `predictedEnd` sends the card: the way it's armed or flung, or
    /// back, which it writes.
    static func release(
        _ drag: CardDrag,
        predictedEnd: CGSize,
        threshold: CGFloat,
        events: CardStackEvents
    ) -> SwipeDirection? {
        let direction = drag.released(predictedEnd: predictedEnd, threshold: threshold)
        if direction == nil, drag.phase != .idle {
            events.returned()
        }
        return direction
    }
}

/// What the deck tells the app: each swipe, each undo, and when few cards are left.
struct CardStackHandlers<ID: Hashable & Sendable> {
    /// Runs as a card leaves the deck.
    let onSwipe: (CardSwipe<ID>) -> Void
    /// Runs as undo brings a card back.
    let onUndo: (CardSwipe<ID>) -> Void
    /// Runs as the last few cards are left; nil where the app has no more.
    let onNeedsMore: (() -> Void)?

    /// What a swipe does: keeps it, writes it, tells the app, and, with `remaining` cards left after it, asks the app
    /// for more where few are left, and writes the deck emptied where none are.
    @MainActor
    func commit(
        _ swipe: CardSwipe<ID>,
        source: CardStackSource,
        remaining: Int,
        state: CardStackState<ID>,
        events: CardStackEvents
    ) {
        state.record(swipe)
        events.swiped(swipe.direction, kind: swipe.kind, source: source, id: swipe.id)
        onSwipe(swipe)
        if let onNeedsMore, remaining <= CardStackMetrics.prefetchRemaining {
            events.prefetchRequested(remaining: remaining)
            onNeedsMore()
        }
        if remaining == 0 {
            events.emptied()
        }
    }

    /// What undo does: brings the last card back and tells the app, or writes that it couldn't. The card undone.
    @MainActor
    @discardableResult
    func undo(state: CardStackState<ID>, events: CardStackEvents) -> CardSwipe<ID>? {
        guard let swipe = state.takeBack() else {
            events.undoUnavailable()
            return nil
        }
        events.undone(id: swipe.id)
        onUndo(swipe)
        return swipe
    }
}

/// What a person asked of the top card through VoiceOver, Voice Control or Full Keyboard Access.
enum CardStackAction: Hashable, Sendable {
    /// Swipe it that way.
    case swipe(SwipeDirection)
    /// Bring the last card back.
    case undo
}

/// Where a swipe came from, as the log writes it.
enum CardStackSource: CaseIterable {
    /// A drag let go past the threshold, or flung.
    case gesture
    /// An action by name, through VoiceOver, Voice Control or Full Keyboard Access.
    case accessibility
    /// The app, through ``CardStackState``: a button of its own, or its code.
    case app
}

/// A card leaving the deck, drawn over it until it's gone.
struct CardDeparture: Identifiable, Equatable {
    /// Where a leaving card ends.
    struct End: Equatable {
        /// Its offset, as the screen measures it.
        let offset: CGSize
        /// Its opacity.
        let opacity: Double
    }

    /// The number the departure takes, so a card swiped, undone and swiped again leaves twice.
    let id: Int
    /// The card's identifier, as a hashable value.
    let cardID: AnyHashable
    /// The way it leaves.
    let direction: SwipeDirection
    /// Where it starts, as the screen measures it: where the finger let it go, or the deck's middle.
    let start: CGSize
}

/// Where a drag of the top card has got: how far the finger moved, as the screen measures it, which way it's going,
/// and whether letting go there swipes. A value the deck keeps while the finger is down, and the tests drive.
struct CardDrag: Equatable {
    /// What the drag is doing.
    enum Phase: Equatable {
        /// No drag.
        case idle
        /// A drag short of the threshold, going the way the deck gives a meaning, or nil for one it doesn't, such as
        /// down.
        case dragging(SwipeDirection?)
        /// A drag past the threshold, a way the deck gives a meaning: letting go swipes.
        case armed(SwipeDirection)
    }

    /// What the drag is doing.
    private(set) var phase = Phase.idle
    /// How far the finger moved since it went down, rightward and downward positive, as the screen measures it.
    private(set) var translation = CGSize.zero

    /// A drag at rest.
    init() {}

    /// The way the drag is going, where the deck gives it a meaning.
    var direction: SwipeDirection? {
        switch phase {
        case .idle: nil
        case .dragging(let direction): direction
        case .armed(let direction): direction
        }
    }

    /// Whether letting go now swipes.
    var isArmed: Bool {
        if case .armed = phase { true } else { false }
    }

    /// The drag after the finger has moved `translation` since it went down: going the way it moved most, armed from
    /// `threshold` on where that's one of `directions`.
    func changed(translation: CGSize, threshold: CGFloat, directions: Set<SwipeDirection>) -> CardDrag {
        var next = self
        next.translation = translation
        guard let direction = Self.direction(of: translation), directions.contains(direction) else {
            next.phase = .dragging(nil)
            return next
        }
        let isPast = Self.distance(translation, along: direction) >= threshold
        next.phase = isPast ? .armed(direction) : .dragging(direction)
        return next
    }

    /// How far toward `threshold` the drag has got the way it's going, from 0 to 1; 0 where the way has no meaning.
    func progress(threshold: CGFloat) -> Double {
        guard let direction, threshold > 0 else { return 0 }
        return min(max(Double(Self.distance(translation, along: direction) / threshold), 0), 1)
    }

    /// The way letting go sends the card, with the finger heading for `predictedEnd`: the way it's armed; or, short of
    /// the threshold, the way it's going where the finger is flung on that way past ``CardStackMetrics/flingFactor``
    /// thresholds; else nil, and the card comes back.
    func released(predictedEnd: CGSize, threshold: CGFloat) -> SwipeDirection? {
        switch phase {
        case .armed(let direction):
            return direction
        case .dragging(let direction?):
            let flung = Self.direction(of: predictedEnd) == direction
                && Self.distance(predictedEnd, along: direction) >= threshold * CardStackMetrics.flingFactor
            return flung ? direction : nil
        case .dragging(nil), .idle:
            return nil
        }
    }

    /// The way `translation` goes most: left or right where it's more sideways, up where it's more upward; nil for
    /// down, or no move.
    static func direction(of translation: CGSize) -> SwipeDirection? {
        if abs(translation.width) >= abs(translation.height) {
            translation.width > 0 ? .right : translation.width < 0 ? .left : nil
        } else {
            translation.height < 0 ? .up : nil
        }
    }

    /// How far `translation` goes `direction`.
    static func distance(_ translation: CGSize, along direction: SwipeDirection) -> CGFloat {
        switch direction {
        case .left: -translation.width
        case .right: translation.width
        case .up: -translation.height
        }
    }
}

/// A deck's sizes where it's drawn: its tokens over the theme's, and the distances a swipe is measured by.
struct CardStackMetrics: Hashable {
    /// How far past a fling must head, in thresholds, to swipe a card let go short of its threshold.
    static let flingFactor: CGFloat = 2
    /// How few cards left after a swipe make the deck ask the app for more.
    static let prefetchRemaining = 3
    /// How far past the deck's edge a leaving card goes, in deck sizes, so it's gone before it stops.
    static let departureReach: CGFloat = 1.5

    /// The inset of a stamp from the card's edges.
    let stampPadding: CGFloat

    /// The metrics of a deck with `tokens` in `theme`.
    init(_ tokens: CardStackTokens, in theme: ResolvedTheme) {
        stampPadding = TokenSafety.spacing(tokens.stampPadding, in: theme, standard: theme.spacing.large)
    }

    /// How far a card `width` wide must be dragged to swipe: a quarter of its width, never less than a swipe's
    /// threshold, so a narrow card isn't swiped by a nudge.
    static func threshold(width: CGFloat) -> CGFloat {
        max(width / 4, EdgeSwipeMetrics.threshold)
    }
}

/// What a deck writes to the log, under "ui.card-stack": each swipe, by its way, meaning and source, each undo, with
/// the card's identifier redacted; a drag's start, its threshold crossed and its card come back; the app asked for
/// more; the deck emptied; and an undo refused. Never what a card shows.
struct CardStackEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.card-stack"

    /// Events written to `log`, under the deck's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A card left the deck.
    func swiped(_ direction: SwipeDirection, kind: SwipeActionBar.Kind, source: CardStackSource, id: some Hashable) {
        let action = SwipeActionBarLook.name(of: kind)
        let item = String(describing: id)
        log.info(
            "swiped direction=\(name: direction) action=\(public: action) source=\(name: source) item=\(redacted: item)"
        )
    }

    /// A card came back on top.
    func undone(id: some Hashable) {
        log.info("undone item=\(redacted: String(describing: id))")
    }

    /// A finger started dragging the top card.
    func dragBegan() {
        log.debug("dragBegan")
    }

    /// The drag passed the threshold `direction`.
    func thresholdCrossed(_ direction: SwipeDirection) {
        log.debug("thresholdCrossed direction=\(name: direction)")
    }

    /// The drag let go short, or was cancelled, and the card came back.
    func returned() {
        log.debug("returned")
    }

    /// The deck asked the app for more, `remaining` cards left.
    func prefetchRequested(remaining: Int) {
        log.debug("prefetchRequested remaining=\(remaining)")
    }

    /// The last card left the deck.
    func emptied() {
        log.notice("emptied")
    }

    /// Undo was asked for where there's nothing it can bring back.
    func undoUnavailable() {
        log.warning("undoUnavailable")
    }
}
