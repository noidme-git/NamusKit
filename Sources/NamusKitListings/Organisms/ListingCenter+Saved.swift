import Foundation
import NamusKitCore

// Saved listings: saved and unsaved at once, sent through the outbox, and kept on the device when the backend keeps
// none; a saved listing that has gone stays until it's unsaved.
extension ListingCenter {
    /// Saves a listing among the person's saved listings, or unsaves it.
    ///
    /// The snapshot's ``ListingsSnapshot/savedListings`` show the change at once, a save dated now, while it goes to
    /// the backend through the outbox; when the backend refuses it, the change fails and the saved listings go back
    /// to what they were. A backend that keeps no saved listings, answering ``ListingsError/unsupported``, leaves
    /// them to the device, which keeps them alone. Saving a listing saved already keeps the date it was saved.
    ///
    /// - Parameters:
    ///   - isSaved: Whether the listing is to be saved.
    ///   - id: The listing.
    /// - Returns: The change's key.
    /// - Throws: ``ListingsError/limitReached`` when saving a listing not saved yet while the person has the policy's
    ///   ``Policy/maximumSavedListings``, counting the saves on their way.
    public func setSaved(_ isSaved: Bool, for id: Listing.ID) async throws(ListingsError) -> ListingWrite.ID {
        let saved = shownSavedListings()
        if isSaved, !saved.contains(where: { $0.listingID == id }), saved.count >= policy.maximumSavedListings {
            log.info("A listing wasn't saved: the person has \(saved.count) saved, the most allowed")
            throw .limitReached
        }
        return try await enqueue(.setSaved(isSaved, for: id))
    }

    // MARK: Helpers

    /// The saved listings the snapshot shows: those confirmed, with the saves and unsaves on their way applied in the
    /// order they were made, each save dated when it was made.
    func shownSavedListings() -> [SavedListing] {
        var saved = confirmedSavedListings
        for write in current.writes where write.isOnItsWay {
            guard case .setSaved(let isSaved, let id) = write.request else { continue }
            Self.set(isSaved, for: id, dated: write.creationDate, in: &saved)
        }
        return saved
    }

    /// Applies a save or an unsave the backend applied, or the device keeps alone, dated when the change `writeID`
    /// was made: the backend's own date comes with the next refresh.
    func confirmSaved(_ isSaved: Bool, for id: Listing.ID, by writeID: ListingWrite.ID) {
        let date = current.writes.first { $0.id == writeID }?.creationDate ?? now()
        Self.set(isSaved, for: id, dated: date, in: &confirmedSavedListings)
        if !isSaved {
            current.missingListings.remove(id)
        }
        save(.savedListings)
    }

    /// Keeps the saved listings a refresh read, the latest saved first; a listing no longer saved is no longer missing.
    func keepConfirmed(_ saved: [SavedListing]) {
        confirmedSavedListings = saved.sorted { $0.savedDate > $1.savedDate }
        current.missingListings.formIntersection(saved.map(\.listingID))
    }

    /// Notes that the backend no longer has the listing `id`, when it's saved: it shows as unavailable until it's
    /// unsaved.
    func noteMissing(_ id: Listing.ID) {
        guard shownSavedListings().contains(where: { $0.listingID == id }),
              current.missingListings.insert(id).inserted else { return }
        save(.savedListings)
        publish()
        log.info("The saved listing \(redacted: id) has gone: it shows as unavailable until it's unsaved")
    }

    /// Notes that the backend has the listing `id` again, when it was missing.
    func noteFound(_ id: Listing.ID) {
        guard current.missingListings.remove(id) != nil else { return }
        save(.savedListings)
        log.debug("The saved listing \(redacted: id) is there again")
    }

    /// Saves the listing `id` in `saved`, dated `date`, before those saved no later, or unsaves it; a listing saved
    /// already keeps its date.
    private static func set(_ isSaved: Bool, for id: Listing.ID, dated date: Date, in saved: inout [SavedListing]) {
        let index = saved.firstIndex { $0.listingID == id }
        switch (isSaved, index) {
        case (true, nil):
            let position = saved.firstIndex { $0.savedDate <= date } ?? saved.endIndex
            saved.insert(SavedListing(listingID: id, savedDate: date), at: position)
        case (false, let index?):
            saved.remove(at: index)
        case (true, _?), (false, nil):
            break
        }
    }
}
