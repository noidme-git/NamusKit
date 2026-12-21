import Observation
import SwiftUI

/// A way a card leaves a ``CardStack``: off the left, off the right or off the top, as the screen shows them.
///
/// The directions are physical: right is right in every language, right-to-left ones too, as people expect of a card
/// they throw aside. The app gives each the meaning it has, such as left to pass and right to like.
public enum SwipeDirection: Sendable, Hashable, CaseIterable {
    /// Off the left edge.
    case left
    /// Off the right edge.
    case right
    /// Off the top.
    case up // swiftlint:disable:this identifier_name - left, right and up, the words for a swipe, read best
}

/// One card swiped off a ``CardStack``: which card, which way, and what the app gave that way to mean.
public struct CardSwipe<ID: Hashable & Sendable>: Sendable, Hashable {
    /// The card's identifier.
    public var id: ID
    /// The way it left.
    public var direction: SwipeDirection
    /// What the way means, such as a like.
    public var kind: SwipeActionBar.Kind

    /// A swipe of the card `id` in `direction`, meaning `kind`.
    ///
    /// - Parameters:
    ///   - id: The card's identifier.
    ///   - direction: The way it left.
    ///   - kind: What the way means.
    public init(id: ID, direction: SwipeDirection, kind: SwipeActionBar.Kind) {
        self.id = id
        self.direction = direction
        self.kind = kind
    }
}

/// What a ``CardStack`` keeps between its drawings: the cards swiped off it, which undo brings back, and the swipes and
/// undos the app asks of it, such as a ``SwipeActionBar``'s.
///
/// Keep it in the app's state as long as the deck's cards, and hand it to the deck. A swipe or an undo the app asks
/// for is done by the deck as it next draws, as one a person makes: the card leaves the way it would, and the deck
/// tells the app.
///
/// ```swift
/// @State private var deck = CardStackState<Profile.ID>()
///
/// SwipeActionBar(actions: [.init(.pass), .init(.undo, isEnabled: deck.canUndo), .init(.like)]) { kind in
///     deck.perform(kind)
/// }
/// ```
///
/// Pure state: it writes nothing to the log. The deck writes the swipes and undos it does.
@MainActor
@Observable
public final class CardStackState<ID: Hashable & Sendable> {
    /// How many of the latest swipes undo brings back, one after another.
    public let undoLimit: Int
    /// Every swipe, oldest first: their cards stay off the deck.
    private var swipes: [CardSwipe<ID>] = []
    /// The cards swiped off.
    private(set) var hiddenIDs: Set<ID> = []
    /// How many of the latest swipes undo can bring back now.
    private var undoable = 0
    /// What the app asked, oldest first, for the deck to do as it next draws.
    private(set) var requests: [CardStackRequest] = []
    /// The number the next request takes, so two alike stay two.
    private var nextSerial = 0

    /// Creates the state of a deck with no card swiped yet.
    ///
    /// - Parameter undoLimit: How many of the latest swipes undo brings back, one after another: one by default.
    public init(undoLimit: Int = 1) {
        self.undoLimit = max(undoLimit, 0)
    }

    /// Creates the state of a deck with `swipes` already made, oldest first, such as one opened again partway through
    /// a session: their cards stay off the deck, and undo brings back the latest of them, as many as `undoLimit`
    /// allows, as if they'd just been made.
    ///
    /// - Parameters:
    ///   - swipes: The swipes made, oldest first.
    ///   - undoLimit: How many of the latest swipes undo brings back, one after another: one by default.
    public convenience init(swipes: [CardSwipe<ID>], undoLimit: Int = 1) {
        self.init(undoLimit: undoLimit)
        for swipe in swipes {
            record(swipe)
        }
    }

    /// Whether undo would bring a card back now: true after a swipe, until the swipes undo may bring back are back.
    public var canUndo: Bool {
        undoable > 0
    }

    /// Swipes the top card `direction`, as letting go of it there would; nothing where the deck has no card, or gives
    /// the direction no meaning.
    public func swipe(_ direction: SwipeDirection) {
        ask(.swipe(direction))
    }

    /// Does what `kind` means: undo brings the last card back, and any other swipes the top card the way the deck
    /// gives that meaning; nothing where it gives it none. What a ``SwipeActionBar``'s buttons call.
    public func perform(_ kind: SwipeActionBar.Kind) {
        ask(kind == .undo ? .undo : .perform(kind))
    }

    /// Brings back the card swiped last, on top; nothing where undo can't now.
    public func undo() {
        ask(.undo)
    }

    /// Forgets every swipe, so every card the app gives shows again, such as after the app changes its filters.
    public func reset() {
        swipes = []
        hiddenIDs = []
        undoable = 0
        requests = []
    }

    /// Hands the deck what the app asked, oldest first, and forgets it.
    func takeRequests() -> [CardStackRequest] {
        defer { requests = [] }
        return requests
    }

    /// Keeps `swipe`: its card leaves the deck, and undo can bring it back.
    func record(_ swipe: CardSwipe<ID>) {
        swipes.append(swipe)
        hiddenIDs.insert(swipe.id)
        undoable = min(undoable + 1, undoLimit)
    }

    /// The swipe undo takes back, its card back on the deck; nil where undo can't now.
    func takeBack() -> CardSwipe<ID>? {
        guard undoable > 0, let last = swipes.popLast() else { return nil }
        hiddenIDs.remove(last.id)
        undoable -= 1
        return last
    }

    private func ask(_ action: CardStackRequest.Action) {
        nextSerial += 1
        requests.append(CardStackRequest(serial: nextSerial, action: action))
    }
}

/// Something the app asked a deck to do, numbered so two alike stay two.
struct CardStackRequest: Equatable {
    /// What the app asked.
    enum Action: Equatable {
        /// Swipe the top card that way.
        case swipe(SwipeDirection)
        /// Swipe the top card the way that means this.
        case perform(SwipeActionBar.Kind)
        /// Bring the last card back.
        case undo
    }

    /// Its number, counting up from one in the state that took it.
    let serial: Int
    /// What the app asked.
    let action: Action
}
