import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitUI
import Observation

/// The owner's moves on the listing a conversation is about, as the menu of the card pinned over the conversation:
/// Mark as Sold by default, closing the listing as a deal done with the person they're talking to.
///
/// - **What's offered.** ``moves`` are the moves the app offers that the ``NamusKitListings/ListingCenter`` allows the
///   person now, once the moves on their way land, in the app's order; none on someone else's listing. So once Mark
///   as Sold is on its way, it isn't offered again.
/// - **Mark as Sold.** It closes the listing through the centre with a ``NamusKitListings/Listing/Closing`` whose
///   outcome is ``NamusKitListings/Listing/Closing/Outcome/completed`` and whose counterparty is the other person,
///   dated now. The centre queues it, so it's sent once the backend can be reached, after a relaunch too; the card
///   says Sold once the backend applies it.
/// - **Saying so once.** A move the centre or the backend refuses leaves ``failure``, once, with the move and why,
///   for the app to say in its words, as a toast that sets it back to nil; the move is offered again.
///
/// ```swift
/// @State private var actions: ListingConversationActions
///
/// ProductCard(ProductSummary(conversationAbout: listing, at: now), menuItems: actions.menuItems) {
///     open(listing)
/// } accessory: {
///     EmptyView()
/// }
/// .productCardStyle(.list)
/// ```
///
/// It logs under "listings-ui.conversation": at debug the moves offered, at info a move the person made, and at
/// warning one that couldn't be made, by the error's kind. The listing's identifier is redacted, and the other person
/// is never written.
@MainActor
@Observable
public final class ListingConversationActions {
    /// A move that couldn't be made, and why.
    public struct Failure: Identifiable, Sendable {
        /// The failure's own identifier, so the same failure is shown once.
        public let id: UUID
        /// The move the person made.
        public let move: Listing.Move
        /// Why it couldn't be made.
        public let error: ListingsError
    }

    /// The moves offered now: those the app offers that the centre allows the person on the listing, in the app's
    /// order; none on someone else's listing.
    public private(set) var moves: [Listing.Move] = []

    /// The last move that couldn't be made, once, until the app sets it back to nil, as a toast does when it goes;
    /// nil while there's none.
    public var failure: Failure?

    /// The card's menu items, one for each of ``moves`` that ``ListingWords/move`` has words for, each making its move.
    /// An item's identifier is "listing-move." and the move's raw value, such as "listing-move.close".
    public var menuItems: [MenuAction] {
        moves.compactMap { move in
            words.move(move).map { title in
                MenuAction(id: "listing-move.\(move.rawValue)", title) { [weak self] in
                    self?.choose(move)
                }
            }
        }
    }

    @ObservationIgnored private let center: ListingCenter
    @ObservationIgnored private let listingID: Listing.ID
    @ObservationIgnored private let counterparty: PersonID?
    @ObservationIgnored private let offered: [Listing.Move]
    @ObservationIgnored private let words: ListingWords
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let log: Log
    @ObservationIgnored private let tasks = OwnedTasks<TaskKey>()

    /// Creates the actions and starts following what the centre allows.
    ///
    /// - Parameters:
    ///   - center: The centre that holds the person's listings and sends their moves.
    ///   - listingID: The listing the conversation is about.
    ///   - counterparty: The other person in the conversation, whom a listing marked as sold went to, named as the
    ///     listings backend names people; nil to name no one.
    ///   - moves: The owner's moves the card offers, in order; Mark as Sold alone by default. Edit, which goes through
    ///     a draft, is never offered.
    ///   - words: What each move's item says; the kit's own by default.
    ///   - now: The date now, which dates a closing.
    ///   - log: Where to write what happens, under "listings-ui.conversation".
    public init(
        center: ListingCenter,
        listingID: Listing.ID,
        counterparty: PersonID?,
        moves: [Listing.Move] = [.close],
        words: ListingWords = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "listings-ui.conversation"
        self.center = center
        self.listingID = listingID
        self.counterparty = counterparty
        offered = moves.filter { $0.mover == .owner && $0 != .edit }
        self.words = words
        self.now = now
        self.log = log
        tasks.run(.follow, Task { [weak self, center, listingID] in
            for await _ in center.snapshots() {
                let allowed = await center.ownerMoves(for: listingID)
                guard !Task.isCancelled else { return }
                self?.show(allowed)
            }
        })
    }

    /// Makes `move` on the listing: Mark as Sold closes it as a deal done with the other person, dated now.
    ///
    /// - Parameter move: One of the owner's moves.
    /// - Returns: The change's key once the centre queued it; nil when the centre refused it, which ``failure`` says.
    @discardableResult
    public func perform(_ move: Listing.Move) async -> ListingWrite.ID? {
        let closing = move == .close
            ? Listing.Closing(outcome: .completed, counterparty: counterparty, closedDate: now())
            : nil
        let write: ListingWrite.ID
        do throws(ListingsError) {
            write = try await center.apply(move, to: listingID, closing: closing)
        } catch {
            fail(move, error)
            return nil
        }
        log.info("Made the move \(public: move.rawValue) on the listing \(redacted: listingID)")
        tasks.run(.outcome(write), Task { [weak self, center] in
            let state = await center.outcome(of: write)
            self?.tasks.finish(.outcome(write))
            if case .failed(let error) = state {
                self?.fail(move, error)
            }
        })
        return write
    }

    // MARK: Helpers

    /// Makes the move a menu item chose, owned by the model, so it's cancelled when the model goes; a second choice of
    /// it while the first is on its way to the centre does nothing, so a double tap closes once.
    private func choose(_ move: Listing.Move) {
        guard tasks.task(for: .choice(move)) == nil else {
            log.debug("Chose the move \(public: move.rawValue) again while it's on its way: nothing to do")
            return
        }
        tasks.run(.choice(move), Task { [weak self] in
            await self?.perform(move)
            self?.tasks.finish(.choice(move))
        })
    }

    /// Offers the moves the app offers among those the centre allows now.
    private func show(_ allowed: [Listing.Move]) {
        let shown = offered.filter(allowed.contains)
        guard shown != moves else { return }
        moves = shown
        log.debug("Offers \(public: shown.count) moves on the listing \(redacted: listingID)")
    }

    /// Says once that `move` couldn't be made.
    private func fail(_ move: Listing.Move, _ error: ListingsError) {
        log.warning("Couldn't make the move \(public: move.rawValue) on the listing \(redacted: listingID): \(error)")
        failure = Failure(id: UUID(), move: move, error: error)
    }
}

extension ListingConversationActions {
    /// The model's tasks.
    private enum TaskKey: Hashable, Sendable {
        /// Following what the centre allows.
        case follow
        /// Making a move a menu item chose.
        case choice(Listing.Move)
        /// Following a move sent to its end.
        case outcome(ListingWrite.ID)
    }
}
