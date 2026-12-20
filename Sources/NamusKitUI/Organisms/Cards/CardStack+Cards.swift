import SwiftUI

/// A card the deck draws, and where.
struct DrawnCard<Item: Identifiable>: Identifiable {
    /// The card, as the app gave it.
    let item: Item
    /// Where the deck draws it.
    let place: CardPlace

    /// The card's own identifier, so a card stays the same view from under the top one to its way off.
    var id: Item.ID {
        item.id
    }
}

/// Where the deck draws a card.
enum CardPlace: Equatable {
    /// Under the top card: still, and skipped by VoiceOver and touch.
    case behind
    /// On top: it follows the finger, and VoiceOver reads it as the deck.
    case top
    /// On its way off the deck.
    case leaving(CardFlight)

    /// The way off of a card leaving; nil for a card on the deck.
    var flight: CardFlight? {
        if case .leaving(let flight) = self { flight } else { nil }
    }
}

/// A card's way off the deck, as the deck drew it when it left.
struct CardFlight: Equatable {
    /// The number of the swipe that sent it, so a card swiped, undone and swiped again leaves twice.
    let id: Int
    /// The way it leaves.
    let direction: SwipeDirection
    /// Where it starts, as the screen measures it: where the finger let it go, or the deck's middle.
    let start: CGSize
    /// The stamp it showed as the finger let it go, which stays on it as it leaves; nil for a swipe without a drag.
    let stamp: CardStamp?
}

/// The stamp on a card: what letting it go does, the way it goes, and how far a drag has got toward the threshold.
struct CardStamp: Equatable {
    /// The way the card goes, which sets the side the stamp shows on.
    let direction: SwipeDirection
    /// What that way means, which the stamp names in its tone.
    let kind: SwipeActionBar.Kind
    /// How far toward the threshold the drag got, from 0 to 1.
    let progress: Double
}

/// A card leaving the deck: the card as it was when it left, so it's drawn until it's gone even where the app has
/// taken it out of its items since, and its way off.
struct CardDeparture<Item: Identifiable>: Identifiable {
    /// The card, as the app gave it when it left.
    let item: Item
    /// Its way off.
    let flight: CardFlight

    /// The number of the swipe that sent it.
    var id: Int {
        flight.id
    }
}

/// Where a leaving card ends.
struct CardDepartureEnd: Equatable {
    /// Its offset, as the screen measures it.
    let offset: CGSize
    /// Its opacity.
    let opacity: Double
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
