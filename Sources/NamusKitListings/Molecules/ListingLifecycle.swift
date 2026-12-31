import Foundation

/// The moves that take a listing from state to state, and the states a listing may be deleted in: the
/// marketplace's rules for a listing's life.
///
/// ``standard`` is a common marketplace's table, and an app changes it with ``adding(_:)`` and ``removing(_:)``:
///
/// | From | The owner's moves | The moderators' moves | Time's |
/// |---|---|---|---|
/// | draft | submit to in review or live; edit | | |
/// | in review | edit | approve to live; reject to rejected | |
/// | live | edit, staying live or going to review; pause; close | remove | expire |
/// | paused | resume to live or in review; edit, staying paused or going to review; close | remove | expire |
/// | expired | renew to in review or live; edit | | |
/// | rejected | edit; submit to in review or live; appeal to in review | | |
/// | removed | appeal to in review | reinstate to live | |
/// | closed | none | | |
///
/// ```swift
/// let relisting = ListingLifecycle.standard.adding([.init(.closed, .renew, .live)])
/// ```
///
/// Where a move may lead to more than one state, the backend's answer decides between them. The backend is the
/// authority: a state it gives is taken even when the table has no move to it, and the code that takes it logs that.
/// Pure value code: it doesn't log.
public struct ListingLifecycle: Sendable, Hashable {
    /// The moves the table allows, each from a state to a state.
    public private(set) var transitions: Set<Transition>
    /// The states a listing may be deleted in. Deleting isn't a move: it takes the listing away in any state listed.
    public var deletableStates: Set<Listing.State>

    /// Creates a lifecycle from its moves.
    ///
    /// - Parameters:
    ///   - transitions: The moves it allows, each from a state to a state.
    ///   - deletableStates: The states a listing may be deleted in; every state by default.
    public init(
        _ transitions: some Sequence<Transition>,
        deletableStates: Set<Listing.State> = Set(Listing.State.allCases)
    ) {
        self.transitions = Set(transitions)
        self.deletableStates = deletableStates
    }

    /// A common marketplace's lifecycle: the table above, with a listing deletable in every state.
    public static let standard = ListingLifecycle([
        Transition(.draft, .submit, .inReview), Transition(.draft, .submit, .live), Transition(.draft, .edit, .draft),
        Transition(.inReview, .edit, .inReview), Transition(.inReview, .approve, .live),
        Transition(.inReview, .reject, .rejected),
        Transition(.live, .edit, .live), Transition(.live, .edit, .inReview), Transition(.live, .pause, .paused),
        Transition(.live, .close, .closed), Transition(.live, .remove, .removed), Transition(.live, .expire, .expired),
        Transition(.paused, .resume, .live), Transition(.paused, .resume, .inReview),
        Transition(.paused, .edit, .paused), Transition(.paused, .edit, .inReview),
        Transition(.paused, .close, .closed), Transition(.paused, .remove, .removed),
        Transition(.paused, .expire, .expired),
        Transition(.expired, .renew, .inReview), Transition(.expired, .renew, .live),
        Transition(.expired, .edit, .expired),
        Transition(.rejected, .edit, .rejected), Transition(.rejected, .submit, .inReview),
        Transition(.rejected, .submit, .live), Transition(.rejected, .appeal, .inReview),
        Transition(.removed, .appeal, .inReview), Transition(.removed, .reinstate, .live)
    ])

    /// Whether `move` may be made from `state`.
    public func allows(_ move: Listing.Move, from state: Listing.State) -> Bool {
        transitions.contains { $0.from == state && $0.move == move }
    }

    /// The moves `mover` may make from `state`, in the order ``Listing/Move`` lists them.
    public func moves(from state: Listing.State, by mover: Listing.Move.Mover) -> [Listing.Move] {
        Listing.Move.allCases.filter { $0.mover == mover && allows($0, from: state) }
    }

    /// The states `move` may lead to from `state`; empty when it isn't allowed.
    public func states(after move: Listing.Move, from state: Listing.State) -> Set<Listing.State> {
        Set(transitions.lazy.filter { $0.from == state && $0.move == move }.map(\.to))
    }

    /// This lifecycle with `transitions` allowed too.
    public func adding(_ transitions: some Sequence<Transition>) -> ListingLifecycle {
        var lifecycle = self
        lifecycle.transitions.formUnion(transitions)
        return lifecycle
    }

    /// This lifecycle without `transitions`.
    public func removing(_ transitions: some Sequence<Transition>) -> ListingLifecycle {
        var lifecycle = self
        lifecycle.transitions.subtract(transitions)
        return lifecycle
    }

    /// The moves `listing`'s owner may make at `date`, from its state then (``Listing/state(at:lifecycle:)``), in
    /// the order ``Listing/Move`` lists them. Appeal is among them only while the latest decision's appeal is open
    /// (`ModerationDecision.Appeal.isOpen(at:)`, in NamusKitModeration).
    public func ownerMoves(for listing: Listing, at date: Date) -> [Listing.Move] {
        let isAppealOpen = listing.moderation?.decision.appeal?.isOpen(at: date) ?? false
        return moves(from: listing.state(at: date, lifecycle: self), by: .owner).filter { move in
            move != .appeal || isAppealOpen
        }
    }

    /// Whether `listing` may be deleted at `date`: its state then is one of ``deletableStates``.
    public func canDelete(_ listing: Listing, at date: Date) -> Bool {
        deletableStates.contains(listing.state(at: date, lifecycle: self))
    }

    // swiftlint:disable identifier_name - a move from a state to a state: the words read best
    /// A move a lifecycle allows, from a state to a state.
    public struct Transition: Sendable, Hashable {
        /// The state the move is made from.
        public var from: Listing.State
        /// The move.
        public var move: Listing.Move
        /// The state the move leads to.
        public var to: Listing.State

        /// Creates a move from `from` to `to`.
        ///
        /// - Parameters:
        ///   - from: The state it's made from.
        ///   - move: The move.
        ///   - to: The state it leads to.
        public init(_ from: Listing.State, _ move: Listing.Move, _ to: Listing.State) {
            self.from = from
            self.move = move
            self.to = to
        }
    }
    // swiftlint:enable identifier_name
}
