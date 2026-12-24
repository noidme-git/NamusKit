import Foundation

extension ListingsSnapshot {
    /// The snapshot as time leaves it at `date`, with no word from the backend: listings past their expiration date
    /// expired as `lifecycle` allows, open offers past theirs expired, placements past their end date ended, and
    /// allowances past their end date gone.
    ///
    /// Pure value code: the same snapshot at the same date gives the same snapshot. Drafts, writes and the catalogue
    /// don't change with time.
    public func advanced(to date: Date, lifecycle: ListingLifecycle) -> ListingsSnapshot {
        var snapshot = self
        snapshot.ownListings = ownListings.map { $0.advanced(to: date, lifecycle: lifecycle) }
        snapshot.viewedListings = viewedListings.map { $0.advanced(to: date, lifecycle: lifecycle) }
        snapshot.offers = offers.map { offer in
            var offer = offer
            offer.state = offer.state(at: date)
            return offer
        }
        snapshot.allowances = allowances.filter { $0.isValid(at: date) }
        return snapshot
    }

    /// The first moment after `date` at which time changes the snapshot or what it shows: a listing's expiration
    /// while `lifecycle` lets it expire, an open offer's expiration and the first moment `negotiation` takes an answer
    /// to it, a placement's start or end, or an allowance's end or renewal. Nil when nothing waits on time.
    public func nextChange(
        after date: Date,
        lifecycle: ListingLifecycle,
        negotiation: ListingOffer.Negotiation
    ) -> Date? {
        var dates: [Date] = []
        for listing in ownListings + viewedListings {
            if let expirationDate = listing.expirationDate,
               lifecycle.states(after: .expire, from: listing.state).isEmpty == false {
                dates.append(expirationDate)
            }
            for placement in listing.placements where placement.state == .active {
                dates.append(placement.startDate)
                dates.append(contentsOf: placement.endDate.map { [$0] } ?? [])
            }
        }
        for offer in offers where offer.isOpen(at: date) {
            dates.append(contentsOf: offer.expirationDate.map { [$0] } ?? [])
            dates.append(negotiation.earliestAnswerDate(for: offer))
        }
        for allowance in allowances {
            dates.append(contentsOf: [allowance.endDate, allowance.renewalDate].compactMap { $0 })
        }
        return dates.filter { $0 > date }.min()
    }
}

extension Listing {
    /// The listing as time leaves it at `date`: expired as `lifecycle` allows once past its expiration date, and its
    /// active placements ended once past their end date.
    fileprivate func advanced(to date: Date, lifecycle: ListingLifecycle) -> Listing {
        var listing = self
        listing.state = state(at: date, lifecycle: lifecycle)
        listing.placements = placements.map { placement in
            var placement = placement
            if placement.state == .active, let endDate = placement.endDate, endDate <= date {
                placement.state = .ended
            }
            return placement
        }
        return listing
    }
}
