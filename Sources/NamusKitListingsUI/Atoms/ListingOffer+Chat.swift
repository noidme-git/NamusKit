import Foundation
import NamusKitChatUI
import NamusKitListings
import NamusKitUI

extension ListingOffer.Step {
    /// The step a conversation's offer `record` takes on `listing`, for the centre to apply through its rules, with
    /// ``NamusKitListings/ListingCenter/receive(_:from:at:)``.
    ///
    /// A make names the listing, an amount and its currency; a counter, an accept, a decline and a withdrawal answer
    /// `offer`. The step keeps only what the listings kit needs, so whatever it would drop is checked first: a make's
    /// currency is the listing's price's, an answer's is the offer's, and an accept accepts the offer's latest amount,
    /// so it never agrees to an amount nobody saw. The record's subject is the caller's to read: `listing` is the one
    /// the conversation, or the record's own subject, is about.
    ///
    /// ```swift
    /// let step = try ListingOffer.Step(record, on: listing, answering: snapshot.offers.first { $0.id == offerID })
    /// ```
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - record: The step as the conversation carries it.
    ///   - listing: The listing the offer is on.
    ///   - offer: The offer an answer answers, as it stands; nil, the default, for a make, which ignores it.
    /// - Throws: ``NamusKitListings/ListingsError/invalidAmount`` for another currency, or an accept of another amount
    ///   than the offer's latest; ``NamusKitListings/ListingsError/notAllowed`` for a make on a listing with no price,
    ///   or an answer to an offer on another listing; ``NamusKitListings/ListingsError/notFound`` for an answer with no
    ///   offer, or another one.
    public init(
        _ record: MessageRecord.Offer,
        on listing: Listing,
        answering offer: ListingOffer? = nil
    ) throws(ListingsError) {
        guard let id = ListingOffer.ID(rawValue: record.id.rawValue) else { throw .malformed }
        switch record.step {
        case .make:
            guard let pricing = listing.content.pricing else { throw .notAllowed }
            guard record.currencyCode == pricing.currencyCode, let amount = record.amount else {
                throw .invalidAmount
            }
            self = .make(id, listing: listing.id, amount: amount, currencyCode: record.currencyCode)
        case .counter, .accept, .decline, .withdraw:
            let offer = try Self.answered(offer, id: id, on: listing)
            guard record.currencyCode == offer.currencyCode else { throw .invalidAmount }
            self = .respond(id, try Self.response(record, to: offer))
        }
    }

    /// `offer`, checked to be the one with `id`, on `listing`.
    static func answered(_ offer: ListingOffer?, id: ListingOffer.ID, on listing: Listing) throws(ListingsError)
        -> ListingOffer {
        guard let offer, offer.id == id else { throw .notFound }
        guard offer.listingID == listing.id else { throw .notAllowed }
        return offer
    }

    /// The answer `record` gives `offer`, an accept checked to accept its latest amount.
    private static func response(_ record: MessageRecord.Offer, to offer: ListingOffer) throws(ListingsError)
        -> ListingOffer.Response {
        switch record.step {
        case .counter:
            guard let amount = record.amount else { throw .invalidAmount }
            return .counter(amount)
        case .accept:
            guard record.amount == offer.latest.amount else { throw .invalidAmount }
            return .accept
        case .decline:
            return .decline
        case .withdraw:
            return .withdraw
        case .make:
            throw .notAllowed
        }
    }
}

extension MessageRecord.Offer {
    /// The record a conversation carries for `step` on `listing`, the conversation's own subject, so the other phone
    /// takes the same step: a make in the listing's currency, an answer in the offer's, and an accept naming the
    /// offer's latest amount, as the conversation shows it.
    ///
    /// ```swift
    /// let record = try MessageRecord.Offer(step, on: listing, answering: offer, expirationDate: lapse)
    /// ```
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - step: The make or the answer.
    ///   - listing: The listing the offer is on.
    ///   - offer: The offer an answer answers, as it stands; nil, the default, for a make, which ignores it.
    ///   - expirationDate: When a make or a counter lapses unanswered, such as the end of the marketplace's answer
    ///     window; nil, the default, for never. The other steps ignore it.
    /// - Throws: ``NamusKitListings/ListingsError/invalidAmount`` for a make in another currency than the listing's
    ///   price's, or an amount that isn't above zero; ``NamusKitListings/ListingsError/notAllowed`` for a make on
    ///   another listing or one with no price, or an answer to an offer on another listing;
    ///   ``NamusKitListings/ListingsError/notFound`` for an answer with no offer, or another one.
    public init(
        _ step: ListingOffer.Step,
        on listing: Listing,
        answering offer: ListingOffer? = nil,
        expirationDate: Date? = nil
    ) throws(ListingsError) {
        guard let id = ID(rawValue: step.offerID.rawValue) else { throw .malformed }
        let record: Self?
        switch step {
        case .make(_, let listingID, let amount, let currencyCode):
            guard listingID == listing.id, let pricing = listing.content.pricing else { throw .notAllowed }
            guard currencyCode == pricing.currencyCode else { throw .invalidAmount }
            record = Self(
                id: id, step: .make, amount: amount, currencyCode: currencyCode, expirationDate: expirationDate
            )
        case .respond(let offerID, let response):
            let offer = try ListingOffer.Step.answered(offer, id: offerID, on: listing)
            record = Self(id: id, answer: response, to: offer, expirationDate: expirationDate)
        }
        guard let record else { throw .invalidAmount }
        self = record
    }

    /// The record of `response` to `offer`: a counter's amount, or an accept of the latest, in the offer's currency;
    /// nil for a counter of nothing above zero.
    private init?(id: ID, answer response: ListingOffer.Response, to offer: ListingOffer, expirationDate: Date?) {
        let currencyCode = offer.currencyCode
        switch response {
        case .counter(let amount):
            self.init(
                id: id, step: .counter, amount: amount, currencyCode: currencyCode, expirationDate: expirationDate
            )
        case .accept:
            self.init(id: id, step: .accept, amount: offer.latest.amount, currencyCode: currencyCode)
        case .decline:
            self.init(id: id, step: .decline, amount: nil, currencyCode: currencyCode)
        case .withdraw:
            self.init(id: id, step: .withdraw, amount: nil, currencyCode: currencyCode)
        }
    }
}
