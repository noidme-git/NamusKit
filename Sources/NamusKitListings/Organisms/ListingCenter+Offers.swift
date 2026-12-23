import Foundation
import NamusKitCore

// Offers: the person's own steps, sent to the backend.
extension ListingCenter {
    /// Makes an offer of `amount` on someone else's listing, in the listing's currency.
    ///
    /// - Returns: The change's key.
    /// - Throws: What the policy's ``Policy/negotiation`` says the make breaks, counting the offers on their way, and
    ///   the backend's error when the listing has to be read and can't be.
    public func makeOffer(_ amount: Decimal, on id: Listing.ID) async throws(ListingsError) -> ListingWrite.ID {
        let listing = try await known(id)
        let currencyCode = listing.content.pricing?.currencyCode ?? ""
        let step = ListingOffer.Step.make(ListingOffer.ID(), listing: id, amount: amount, currencyCode: currencyCode)
        _ = try policy.negotiation.applying(
            step, by: account, listing: listing, offer: nil, openOffers: expectedOffers(), at: now()
        )
        return try await enqueue(.offer(step))
    }

    /// Answers an offer as the person: counters, accepts, declines or withdraws it.
    ///
    /// - Returns: The change's key.
    /// - Throws: ``ListingsError/notFound`` for an offer the centre doesn't hold, and what the policy's
    ///   ``Policy/negotiation`` says the answer breaks, once the answers on their way land.
    public func respond(
        to id: ListingOffer.ID,
        with response: ListingOffer.Response
    ) async throws(ListingsError) -> ListingWrite.ID {
        guard let offer = expectedOffers().first(where: { $0.id == id }) else { throw .notFound }
        let listing = try await known(offer.listingID)
        let offers = expectedOffers()
        let step = ListingOffer.Step.respond(id, response)
        _ = try policy.negotiation.applying(
            step, by: account, listing: listing, offer: offers.first { $0.id == id }, openOffers: offers, at: now()
        )
        return try await enqueue(.offer(step), expirationDate: offer.expirationDate)
    }

    // MARK: Helpers

    /// Puts `offer` first among the offers, replacing the copy held, and keeps them for the next launch.
    func keep(_ offer: ListingOffer) {
        current.offers.removeAll { $0.id == offer.id }
        current.offers.insert(offer, at: 0)
        save(.offers)
    }

    /// The offers as they'll stand once the person's steps on their way land.
    func expectedOffers() -> [ListingOffer] {
        var offers = current.offers
        for write in current.writes where write.isOnItsWay {
            guard case .offer(let step) = write.request else { continue }
            let kept = offers.first { $0.id == step.offerID }
            let listingID: Listing.ID? = switch step {
            case .make(_, let listing, _, _): listing
            case .respond: kept?.listingID
            }
            guard let listing = listingID.flatMap(current.listing),
                  let offer = try? policy.negotiation.applying(
                    step, by: account, listing: listing, offer: kept, openOffers: offers, at: write.creationDate
                  ) else { continue }
            offers.removeAll { $0.id == offer.id }
            offers.insert(offer, at: 0)
        }
        return offers
    }
}
