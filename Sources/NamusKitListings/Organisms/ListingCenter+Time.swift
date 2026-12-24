import Foundation
import NamusKitCore

// The moves time makes: waiting on the clock for the next one, and applying it.
extension ListingCenter {
    /// Waits, on the centre's clock, for the next moment time changes the snapshot, while started; replaces the wait
    /// running before it.
    func watchTime() {
        guard isStarted else { return }
        let date = now()
        let next = current.nextChange(after: date, lifecycle: policy.lifecycle, negotiation: policy.negotiation)
        guard let next else {
            tasks.cancel(.expiry)
            return
        }
        let wait = Duration.seconds(next.timeIntervalSince(date))
        let stopwatch = stopwatch
        tasks.run(.expiry, Task { [weak self] in
            do {
                try await stopwatch.sleep(for: wait)
            } catch {
                return
            }
            await self?.advanceTime()
        })
    }

    /// Applies the moves time has made by now, keeps the parts they changed, publishes the snapshot as new, and reads
    /// the allowances again once one has renewed.
    func advanceTime() {
        let date = now()
        let before = current
        current = current.advanced(to: date, lifecycle: policy.lifecycle)
        current.timeChangeDate = date
        let listingsBefore = before.ownListings + before.viewedListings
        let listingsNow = current.ownListings + current.viewedListings
        let changedListings = zip(listingsBefore, listingsNow).filter { $0 != $1 }.count
        let changedOffers = zip(before.offers, current.offers).filter { $0 != $1 }.count
        let endedAllowances = before.allowances.count - current.allowances.count
        if before.ownListings != current.ownListings {
            save(.ownListings)
        }
        if before.viewedListings != current.viewedListings {
            saveViewedListings()
        }
        if changedOffers > 0 {
            save(.offers)
        }
        if endedAllowances > 0 {
            save(.allowances)
        }
        log.info("""
            Time moved \(changedListings) listings and \(changedOffers) offers, and ended \(endedAllowances) allowances
            """)
        publish()
        if current.allowances.contains(where: { $0.renewalDate.map { $0 <= date } ?? false }) {
            readAllowancesAgain()
        }
    }
}
