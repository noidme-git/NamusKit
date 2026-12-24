import Foundation
import NamusKitCore
import Synchronization

// Saved-search alerts: which searches are due, what's new for each, and what alerted, kept across launches.
extension ListingCenter {
    /// The most listings a check reads for one search, newest first.
    static let alertReadLimit = 100
    /// The most listings a search's record remembers alerting; past it, the oldest count as seen.
    static let rememberedAlertCount = 500

    /// What a saved search alerted, kept across launches, so that no listing alerts twice.
    struct AlertRecord: Codable, Hashable {
        /// When the search last alerted; nil when it never has.
        var lastAlertDate: Date?
        /// The listings the search alerted, each with the date it counts as posted, while that's later than the
        /// search's ``seenDate(of:)``.
        var alertedListings: [Listing.ID: Date] = [:]
        /// The latest date a listing counts as posted among those the record let go of to stay within
        /// ``ListingCenter/rememberedAlertCount``: one posted then or before counts as seen; nil when it let go of
        /// none.
        var seenUntil: Date?
    }

    /// Looks for new listings that match the person's saved searches whose alerts are due, by the policy's
    /// ``Policy/alertSchedule``, and yields an alert for each search that has some, on the stream it returns.
    ///
    /// Run it from the app's background refresh, and tell the person of each alert in the app's own words:
    ///
    /// ```swift
    /// for await alert in await listings.checkSavedSearches() {
    ///     await notifications.post(newListingsNotification(for: alert))
    /// }
    /// ```
    ///
    /// A listing is new for a search when it was posted after the person saved the search or last looked at its
    /// results (``markViewed(_:)``), it isn't the person's own, and it was never in an alert of the search before:
    /// each alert is recorded as the stream hands it over, and kept across launches. The searches are checked one at
    /// a time as the stream is read, each by one search of the backend, newest first, up to its hundred newest
    /// listings. A search that has nothing new, or that the backend can't run now, stays due for the next check.
    /// Stopping the reading task stops the check.
    ///
    /// An app whose backend alerts the person itself, as the searches' ``SavedSearch/alerts`` ask, doesn't call it.
    ///
    /// - Returns: A stream of the alerts, which ends once every due search is checked.
    public func checkSavedSearches() -> AsyncStream<SavedSearchAlert> {
        let date = now()
        let searches = expectedSearches()
        let searchIDs = Set(searches.map(\.id))
        if alertRecords.keys.contains(where: { !searchIDs.contains($0) }) {
            alertRecords = alertRecords.filter { searchIDs.contains($0.key) }
            saveAlertRecords()
        }
        let due = searches.filter { search in
            policy.alertSchedule.isDue(search.alerts, lastAlertDate: alertRecords[search.id]?.lastAlertDate, at: date)
        }
        log.info("Checking \(due.count) of \(searches.count) saved searches for new listings")
        let queue = DueSearches(due.map(\.id))
        return AsyncStream(unfolding: { [weak self] in
            while !Task.isCancelled, let id = queue.next() {
                if let alert = await self?.alert(for: id) {
                    return alert
                }
            }
            return nil
        })
    }

    // MARK: Helpers

    /// The alert of the saved search `id`, recorded; nil when it has nothing new, is no longer due, or can't be
    /// searched now.
    private func alert(for id: SavedSearch.ID) async -> SavedSearchAlert? {
        guard let search = expectedSearches().first(where: { $0.id == id }) else { return nil }
        let wipes = wipeCount
        let found: [Listing]
        do throws(ListingsError) {
            let since = (alertRecords[id] ?? AlertRecord()).seenDate(of: search)
            found = try await newestListings(matching: search.query, postedAfter: since)
        } catch {
            log.warning("Couldn't check the saved search \(redacted: id) for new listings: \(error)")
            return nil
        }
        // What a data wipe, another check or a change to the search did while it was searched stands.
        let date = now()
        var record = alertRecords[id] ?? AlertRecord()
        guard wipeCount == wipes, let search = expectedSearches().first(where: { $0.id == id }),
              policy.alertSchedule.isDue(search.alerts, lastAlertDate: record.lastAlertDate, at: date) else {
            return nil
        }
        let new = record.takeNew(from: found, for: search, account: account, at: date)
        if (alertRecords[id] ?? AlertRecord()) != record {
            alertRecords[id] = record
            saveAlertRecords()
        }
        guard !new.isEmpty else {
            log.debug("The saved search \(redacted: id) has no new listings")
            return nil
        }
        log.info("The saved search \(redacted: id) has \(new.count) new listings")
        return SavedSearchAlert(search: search, listings: new)
    }

    /// The newest live listings that match `query`, read page by page until one was posted at or before `date`,
    /// there's no next page, or ``alertReadLimit`` are read.
    private func newestListings(
        matching query: ListingQuery,
        postedAfter date: Date
    ) async throws(ListingsError) -> [Listing] {
        var query = query
        query.sort = .newest
        var listings: [Listing] = []
        var page: String?
        repeat {
            let results = try await service.search(query, page: page)
            listings += results.listings
            let reachesSeen = results.listings.contains { $0.alertPostingDate <= date }
            page = reachesSeen || results.listings.isEmpty ? nil : results.nextPage
        } while page != nil && listings.count < Self.alertReadLimit
        return Array(listings.prefix(Self.alertReadLimit))
    }
}

extension ListingCenter.AlertRecord {
    /// The date a listing posted then or before counts as seen in `search`'s results: when the person saved it or
    /// last looked at its results, or the latest the record let go of, whichever is latest.
    func seenDate(of search: SavedSearch) -> Date {
        [search.lastViewedDate, seenUntil].compactMap { $0 }.reduce(search.creationDate, max)
    }

    /// Takes from `found` the listings new for `search`, newest first: posted after its ``seenDate(of:)``, not
    /// `account`'s, and never alerted; records them as alerted at `date`, and forgets those now counted as seen.
    mutating func takeNew(
        from found: [Listing],
        for search: SavedSearch,
        account: PersonID,
        at date: Date
    ) -> [Listing] {
        let seen = seenDate(of: search)
        alertedListings = alertedListings.filter { $0.value > seen }
        var new: [Listing] = []
        for listing in found where listing.owner != account && listing.alertPostingDate > seen
            && alertedListings[listing.id] == nil && !new.contains(where: { $0.id == listing.id }) {
            new.append(listing)
        }
        guard !new.isEmpty else { return [] }
        new.sort { $0.alertPostingDate > $1.alertPostingDate }
        for listing in new {
            alertedListings[listing.id] = listing.alertPostingDate
        }
        lastAlertDate = date
        let excess = alertedListings.count - ListingCenter.rememberedAlertCount
        if excess > 0 {
            let oldest = alertedListings.sorted { $0.value < $1.value }.prefix(excess)
            for (id, _) in oldest {
                alertedListings[id] = nil
            }
            seenUntil = oldest.map(\.value).reduce(seenUntil ?? .distantPast, max)
        }
        return new
    }
}

extension Listing {
    /// The date a listing counts as posted for saved-search alerts: when it first went live, or when it last changed
    /// for a backend that doesn't say.
    fileprivate var alertPostingDate: Date {
        postedDate ?? modificationDate
    }
}

/// The saved searches a check has still to look at, in order, taken one at a time by the stream that reads them.
private final class DueSearches: Sendable {
    private let ids: Mutex<[SavedSearch.ID]>

    init(_ ids: [SavedSearch.ID]) {
        self.ids = Mutex(ids)
    }

    /// The next search to look at; nil once there's none.
    func next() -> SavedSearch.ID? {
        ids.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }
}
