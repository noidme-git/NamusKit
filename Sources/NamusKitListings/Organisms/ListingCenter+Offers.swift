import Foundation
import NamusKitCore

// Offers: the person's own steps, sent to the backend, and the other side's, carried by a conversation.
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
    ///   ``Policy/negotiation`` says the answer breaks, at the device's date, once the answers on their way land, as
    ///   an answer dated too long before the offer's last change.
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

    /// Takes a step of an offer that `person` took at `date`, as a conversation carried it, and keeps the offer it
    /// makes: the centre works out the offer's state from the steps, through the policy's ``Policy/negotiation``, so
    /// both sides that see the same steps see the same offer.
    ///
    /// Pass the step's own date, as the conversation's signed message gives it, not the date it arrived. An answer
    /// dated more than the negotiation's ``ListingOffer/Negotiation/clockTolerance`` before the offer's last change
    /// is refused, as ``respond(to:with:)`` refuses it on the other side. The date is the signer's word, so drop a
    /// step whose signed date is far from when the conversation got it. A step taken already, as when a message
    /// comes twice, gives back the offer as it stands.
    ///
    /// - Parameters:
    ///   - step: The make or the answer.
    ///   - person: Who took it, as the conversation verified them.
    ///   - date: When they took it.
    /// - Returns: The offer as the step leaves it.
    /// - Throws: ``ListingsError/notFound`` for an answer to an offer the centre doesn't hold,
    ///   ``ListingsError/notAllowed`` for an offer the person has no part in, what the negotiation says the step
    ///   breaks, as an answer dated too long before the offer's last change, and the backend's error when the listing
    ///   has to be read and can't be.
    @discardableResult
    public func receive(
        _ step: ListingOffer.Step,
        from person: PersonID,
        at date: Date
    ) async throws(ListingsError) -> ListingOffer {
        let listingID: Listing.ID
        switch step {
        case .make(_, let listing, _, _):
            listingID = listing
        case .respond(let id, _):
            guard let offer = current.offers.first(where: { $0.id == id }) else { throw .notFound }
            listingID = offer.listingID
        }
        let listing = try await known(listingID)
        let kept = current.offers.first { $0.id == step.offerID }
        if let kept, kept.hasTaken(step, by: person, at: date) {
            log.debug("The offer \(redacted: step.offerID) has the step already: nothing to do")
            return kept
        }
        let offer: ListingOffer
        do throws(ListingsError) {
            offer = try policy.negotiation.applying(
                step, by: person, listing: listing, offer: kept, openOffers: current.offers, at: date
            )
        } catch {
            log.warning("A step of the offer \(redacted: step.offerID) from a conversation was refused: \(error)")
            throw error
        }
        guard offer.side(of: account) != nil else {
            log.warning("A step of the offer \(redacted: step.offerID) from a conversation isn't the person's to see")
            throw .notAllowed
        }
        keep(offer)
        publish()
        log.info("The offer \(redacted: offer.id) is \(public: offer.state.rawValue) after a step from a conversation")
        return offer
    }

    // MARK: Helpers

    /// Puts `offer` first among the offers, replacing the copy held, and keeps them for the next launch.
    func keep(_ offer: ListingOffer) {
        current.offers.removeAll { $0.id == offer.id }
        current.offers.insert(offer, at: 0)
        save(.offers)
    }

    /// The offers as they'll stand once the person's steps on their way land.
    ///
    /// Each step is taken when it was made, or at the offer's last change when that's later: the backend takes a
    /// step when it arrives, after the steps before it, so a step made offline counts after the backend dates the
    /// one before it on its own clock.
    func expectedOffers() -> [ListingOffer] {
        var offers = current.offers
        for write in current.writes where write.isOnItsWay {
            guard case .offer(let step) = write.request else { continue }
            let kept = offers.first { $0.id == step.offerID }
            let listingID: Listing.ID? = switch step {
            case .make(_, let listing, _, _): listing
            case .respond: kept?.listingID
            }
            let date = max(write.creationDate, kept?.modificationDate ?? write.creationDate)
            guard let listing = listingID.flatMap(current.listing),
                  let offer = try? policy.negotiation.applying(
                    step, by: account, listing: listing, offer: kept, openOffers: offers, at: date
                  ) else { continue }
            offers.removeAll { $0.id == offer.id }
            offers.insert(offer, at: 0)
        }
        return offers
    }
}

extension ListingOffer {
    /// Whether the offer already holds `step`, taken by `person` at `date`.
    fileprivate func hasTaken(_ step: Step, by person: PersonID, at date: Date) -> Bool {
        guard let side = side(of: person) else { return false }
        switch step {
        case .make(_, _, let amount, _):
            return side == .buyer && rounds.first == Round(amount: amount, side: .buyer, date: date)
        case .respond(_, .counter(let amount)):
            return rounds.contains(Round(amount: amount, side: side, date: date))
        case .respond(_, .accept):
            return state == .accepted && modificationDate == date
        case .respond(_, .decline):
            return state == .declined && modificationDate == date
        case .respond(_, .withdraw):
            return state == .withdrawn && modificationDate == date
        }
    }
}
