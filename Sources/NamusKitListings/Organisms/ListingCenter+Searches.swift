import Foundation
import NamusKitCore

// Saved searches: saving, deleting and noting them viewed.
extension ListingCenter {
    /// Saves a search, or changes one saved.
    ///
    /// - Returns: The change's key.
    /// - Throws: ``ListingsError/duplicate`` when another saved search has the same query, in the person's locale,
    ///   and ``ListingsError/limitReached`` for a new search once the person has the policy's
    ///   ``Policy/savedSearchLimit``, counting the searches on their way.
    public func saveSearch(_ search: SavedSearch) async throws(ListingsError) -> ListingWrite.ID {
        let searches = expectedSearches()
        let isDuplicate = searches.contains { saved in
            saved.id != search.id && saved.query.isEquivalent(to: search.query, locale: locale)
        }
        guard !isDuplicate else {
            log.info("A search wasn't saved: one saved has the same query")
            throw .duplicate
        }
        if let limit = policy.savedSearchLimit, !searches.contains(where: { $0.id == search.id }),
           searches.count >= limit {
            log.info("A search wasn't saved: the person has \(searches.count) saved, the most allowed")
            throw .limitReached
        }
        return try await enqueue(.saveSearch(search))
    }

    /// Deletes a saved search.
    ///
    /// - Returns: The change's key.
    /// - Throws: ``ListingsError/notFound`` for a search the person hasn't saved.
    public func deleteSearch(_ id: SavedSearch.ID) async throws(ListingsError) -> ListingWrite.ID {
        guard expectedSearches().contains(where: { $0.id == id }) else { throw .notFound }
        return try await enqueue(.deleteSearch(id))
    }

    /// Notes that the person looked at a saved search's results now, so its new listings count from now. It goes after
    /// the person's other changes, and replaces a note for the same search not sent yet.
    ///
    /// - Returns: The change's key.
    /// - Throws: ``ListingsError/notFound`` for a search the person hasn't saved.
    public func markViewed(_ id: SavedSearch.ID) async throws(ListingsError) -> ListingWrite.ID {
        guard expectedSearches().contains(where: { $0.id == id }) else { throw .notFound }
        let earlier = current.writes.filter { write in
            guard case .viewSearch(let searchID, _) = write.request else { return false }
            return searchID == id && write.isOnItsWay
        }
        for write in earlier {
            _ = await cancel(write.id)
        }
        return try await enqueue(.viewSearch(id, at: now()))
    }

    // MARK: Helpers

    /// Notes on the saved search `id` that the person looked at its results at `date`, as the device does alone when
    /// the backend keeps no saved searches: none of its matches is newer than the look.
    func noteViewed(_ id: SavedSearch.ID, at date: Date) {
        guard let index = current.savedSearches.firstIndex(where: { $0.id == id }) else { return }
        current.savedSearches[index].lastViewedDate = date
        current.savedSearches[index].newListingCount = current.savedSearches[index].newListingCount.map { _ in 0 }
        save(.savedSearches)
    }

    /// The saved searches as they'll stand once the saves and deletes on their way land.
    private func expectedSearches() -> [SavedSearch] {
        var searches = current.savedSearches
        for write in current.writes where write.isOnItsWay {
            switch write.request {
            case .saveSearch(let search):
                searches.removeAll { $0.id == search.id }
                searches.append(search)
            case .deleteSearch(let id):
                searches.removeAll { $0.id == id }
            default:
                break
            }
        }
        return searches
    }
}
