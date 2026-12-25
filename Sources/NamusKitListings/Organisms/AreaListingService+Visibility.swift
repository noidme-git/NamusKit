// What the person sees of the listings read: those the visibility shows, with the marketplace's decisions on them.
extension AreaListingService {
    /// `listings` as the person may see them, as the ``ListingVisibility`` decides: in their order, without those it
    /// hides, each it warns about with its warning; all of them, as they are, with no visibility.
    func visible(_ listings: [Listing]) async -> [Listing] {
        guard let visibility, !listings.isEmpty else { return listings }
        return await visibility.visible(listings)
    }

    /// The listings with the marketplace's decisions on them: each with its decision, and rejected or removed when
    /// the decision says so. Any other outcome leaves the listing's state as the area serves it.
    func moderated(_ listings: [Listing]) async -> [Listing] {
        guard let moderation, !listings.isEmpty else { return listings }
        let decisions = await moderation(Set(listings.map(\.id)))
        return listings.map { listing in
            guard let decided = decisions[listing.id] else { return listing }
            var listing = listing
            listing.moderation = decided
            switch decided.decision.outcome {
            case .rejected: listing.state = .rejected
            case .removed: listing.state = .removed
            case .approved, .restricted, .amended, .reinstated, .dismissed: break
            }
            return listing
        }
    }
}
