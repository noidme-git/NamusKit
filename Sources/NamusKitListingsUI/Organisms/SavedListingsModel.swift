import Foundation
import NamusKitCore
import NamusKitListings
import Observation
import SwiftUI

/// The model behind the hearts on a screen of listings: whether each listing is among the person's saved ones, as
/// NamusKitListings' ``NamusKitListings/ListingCenter`` holds them, as a binding a `ProductCard` takes for its heart.
///
/// - **Showing.** ``isSaved(_:)`` follows the centre's ``NamusKitListings/ListingsSnapshot/savedListings``, so a
///   listing saved on another screen, or by a refresh, fills its heart here too.
/// - **Changing.** Setting the binding fills or empties the heart at once and sends the change through the centre,
///   in the order the person made them. The centre shows it at once, and goes back by itself when the backend refuses
///   it, so the heart goes back too.
/// - **Saying so once.** When a change couldn't be made, because the backend refused it or the person has saved the
///   most listings they may, ``failure`` holds it, once, with what to say: show it as a toast, which sets it back to
///   nil.
///
/// ```swift
/// @State private var saved: SavedListingsModel
///
/// var body: some View {
///     ScrollView {
///         ForEach(listings) { listing in
///             ProductCard(ProductSummary(listing, at: now), isSaved: saved.isSaved(listing.id)) { open(listing) }
///         }
///     }
///     .toast(item: $saved.failure) { failure in Toast(failure.message) }
/// }
/// ```
///
/// It logs under "listings-ui.saved": at info a heart a person changed; at warning a change that couldn't be made,
/// by the error's kind. Listings' identifiers are redacted.
@MainActor
@Observable
public final class SavedListingsModel {
    /// A change of a heart that couldn't be made, and what to say about it.
    public struct Failure: Identifiable, Sendable {
        /// The failure's own identifier, so the same failure is shown once.
        public let id: UUID
        /// The listing whose heart couldn't change.
        public let listingID: Listing.ID
        /// What to say, such as "Couldn't save the listing".
        public let message: LocalizedStringResource
    }

    /// The last change that couldn't be made, once, until the app sets it back to nil, as a toast does when it goes;
    /// nil while there's none.
    public var failure: Failure?

    /// The listings the centre holds saved, as last shown.
    private var saved: Set<Listing.ID> = []

    /// The hearts the person changed whose change the centre doesn't show yet: what they asked for.
    private var asked: [Listing.ID: Bool] = [:]

    @ObservationIgnored private let center: ListingCenter
    @ObservationIgnored private let words: ListingWords
    @ObservationIgnored private let log: Log
    @ObservationIgnored private let tasks = OwnedTasks<TaskKey>()
    @ObservationIgnored private let changes: AsyncStream<Change>.Continuation

    /// Creates the model and starts following the centre's saved listings.
    ///
    /// - Parameters:
    ///   - center: The centre that holds the saved listings and sends their changes.
    ///   - words: What a heart that couldn't change says; the kit's own by default.
    ///   - log: Where to write what happens, under "listings-ui.saved".
    public init(center: ListingCenter, words: ListingWords = .standard, log: Log = .disabled) {
        var log = log
        log.category = "listings-ui.saved"
        self.center = center
        self.words = words
        self.log = log
        let (changes, continuation) = AsyncStream.makeStream(of: Change.self)
        self.changes = continuation
        let snapshots = center.snapshots()
        tasks.run(.follow, Task { [weak self] in
            for await snapshot in snapshots {
                self?.show(snapshot.savedListings)
            }
        })
        tasks.run(.send, Task { [weak self, center] in
            for await change in changes {
                await self?.send(change, through: center)
            }
        })
    }

    /// Whether the listing `id` is saved, as a heart shows it and changes it.
    ///
    /// - Parameter id: The listing.
    public func isSaved(_ id: Listing.ID) -> Binding<Bool> {
        Binding(
            get: { self.asked[id] ?? self.saved.contains(id) },
            set: { isSaved in self.setSaved(isSaved, for: id) }
        )
    }

    // MARK: Helpers

    /// Shows the heart as the person asked at once, and queues the change to the centre.
    private func setSaved(_ isSaved: Bool, for id: Listing.ID) {
        guard (asked[id] ?? saved.contains(id)) != isSaved else { return }
        asked[id] = isSaved
        if isSaved {
            log.info("Saved the listing \(redacted: id)")
        } else {
            log.info("Unsaved the listing \(redacted: id)")
        }
        changes.yield(Change(listingID: id, isSaved: isSaved))
    }

    /// Shows the saved listings the centre holds; a heart the person changed follows them once they show its change.
    private func show(_ savedListings: [SavedListing]) {
        saved = Set(savedListings.map(\.listingID))
        asked = asked.filter { id, isSaved in saved.contains(id) != isSaved }
    }

    /// Sends `change` through `center`, then follows it to its end, without holding up the changes after it.
    private func send(_ change: Change, through center: ListingCenter) async {
        let writeID: ListingWrite.ID
        do throws(ListingsError) {
            writeID = try await center.setSaved(change.isSaved, for: change.listingID)
        } catch {
            fail(change, error)
            return
        }
        tasks.run(.outcome(writeID), Task { [weak self, center] in
            let state = await center.outcome(of: writeID)
            self?.tasks.finish(.outcome(writeID))
            if case .failed(let error) = state {
                self?.fail(change, error)
            }
        })
    }

    /// Puts the heart back as the centre shows it, and says once that `change` couldn't be made.
    private func fail(_ change: Change, _ error: ListingsError) {
        if asked[change.listingID] == change.isSaved {
            asked[change.listingID] = nil
        }
        log.warning("Couldn't change whether the listing \(redacted: change.listingID) is saved: \(error)")
        failure = Failure(
            id: UUID(),
            listingID: change.listingID,
            message: words.savingFailed(change.isSaved, error)
        )
    }
}

extension SavedListingsModel {
    /// A heart's change the person made.
    private struct Change: Sendable {
        /// The listing.
        var listingID: Listing.ID
        /// Whether it's to be saved.
        var isSaved: Bool
    }

    /// The model's tasks.
    private enum TaskKey: Hashable, Sendable {
        /// Following the centre's snapshots.
        case follow
        /// Sending the person's changes, in order.
        case send
        /// Following a change sent to its end.
        case outcome(ListingWrite.ID)
    }
}
