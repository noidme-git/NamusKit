import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import Testing

/// An offer's steps between the listings kit and a conversation: each of the five steps becomes the record a
/// conversation carries and comes back the same, in the listing's currency, and a step that names another currency,
/// another listing, or another amount than the one it accepts is refused rather than changed.
struct OfferChatMappingTests {
    static let offerID = ListingOffer.ID.sample("offer-1")

    /// The buyer's offer of 400 euros on the bicycle, made now, waiting for the seller.
    static let made = ListingOffer(
        id: offerID, listingID: Samples.bicycle().id, buyer: Samples.buyer, seller: Samples.seller,
        currencyCode: "EUR", opening: ListingOffer.Round(amount: 400, side: .buyer, date: Samples.now),
        state: .made, modificationDate: Samples.now
    )

    /// A conversation's record of a step of the offer.
    static func record(_ step: OfferSummary.Step, _ amount: Decimal?, _ currencyCode: String = "EUR")
        -> MessageRecord.Offer {
        guard let record = MessageRecord.Offer(
            id: .sample(offerID.rawValue), step: step, amount: amount, currencyCode: currencyCode
        ) else {
            preconditionFailure("The sample record of \(step) breaks a rule of steps")
        }
        return record
    }

    /// A step, the offer it answers, and the record a conversation carries for it.
    struct Carried: Sendable {
        let step: ListingOffer.Step
        let offer: ListingOffer?
        let record: MessageRecord.Offer
    }

    /// The buyer's make of 400 euros on the bicycle.
    static let make = ListingOffer.Step.make(offerID, listing: Samples.bicycle().id, amount: 400, currencyCode: "EUR")

    /// Each of the five steps, and what a conversation carries for it.
    static let steps = [
        Carried(step: make, offer: nil, record: record(.make, 400)),
        Carried(step: .respond(offerID, .counter(420)), offer: made, record: record(.counter, 420)),
        Carried(step: .respond(offerID, .accept), offer: made, record: record(.accept, 400)),
        Carried(step: .respond(offerID, .decline), offer: made, record: record(.decline, nil)),
        Carried(step: .respond(offerID, .withdraw), offer: made, record: record(.withdraw, nil))
    ]

    // MARK: Round trips

    @Test("Each step becomes a conversation's record, and the record the same step", arguments: steps)
    func roundTrip(_ carried: Carried) throws {
        let record = try MessageRecord.Offer(carried.step, on: Samples.bicycle(), answering: carried.offer)
        #expect(record == carried.record)
        #expect(try ListingOffer.Step(record, on: Samples.bicycle(), answering: carried.offer) == carried.step)
    }

    @Test("A make or a counter carries when it lapses, and the other steps none")
    func expiry() throws {
        let lapse = Samples.day(2)
        let bicycle = Samples.bicycle()
        #expect(try MessageRecord.Offer(Self.make, on: bicycle, expirationDate: lapse).expirationDate == lapse)
        let counter = ListingOffer.Step.respond(Self.offerID, .counter(420))
        let countered = try MessageRecord.Offer(counter, on: bicycle, answering: Self.made, expirationDate: lapse)
        #expect(countered.expirationDate == lapse)
        let accept = ListingOffer.Step.respond(Self.offerID, .accept)
        let accepted = try MessageRecord.Offer(accept, on: bicycle, answering: Self.made, expirationDate: lapse)
        #expect(accepted.expirationDate == nil)
    }

    // MARK: Refusals

    @Test("A make or an answer in a currency other than the listing's is refused, both ways")
    func otherCurrency() {
        #expect(throws: ListingsError.invalidAmount) {
            try ListingOffer.Step(Self.record(.make, 400, "USD"), on: Samples.bicycle())
        }
        #expect(throws: ListingsError.invalidAmount) {
            try ListingOffer.Step(Self.record(.counter, 420, "USD"), on: Samples.bicycle(), answering: Self.made)
        }
        #expect(throws: ListingsError.invalidAmount) {
            try ListingOffer.Step(Self.record(.decline, nil, "USD"), on: Samples.bicycle(), answering: Self.made)
        }
        let dollars = ListingOffer.Step.make(
            Self.offerID, listing: Samples.bicycle().id, amount: 400, currencyCode: "USD"
        )
        #expect(throws: ListingsError.invalidAmount) {
            try MessageRecord.Offer(dollars, on: Samples.bicycle())
        }
    }

    @Test("Accepting another amount than the latest is refused, so an accept never takes an amount nobody saw")
    func acceptsAnotherAmount() {
        #expect(throws: ListingsError.invalidAmount) {
            try ListingOffer.Step(Self.record(.accept, 380), on: Samples.bicycle(), answering: Self.made)
        }
    }

    @Test("An answer with no offer to answer, or to another offer, isn't found")
    func noOffer() {
        #expect(throws: ListingsError.notFound) {
            try ListingOffer.Step(Self.record(.decline, nil), on: Samples.bicycle())
        }
        #expect(throws: ListingsError.notFound) {
            try MessageRecord.Offer(.respond(Self.offerID, .decline), on: Samples.bicycle())
        }
        var other = Self.made
        other.id = .sample("offer-2")
        #expect(throws: ListingsError.notFound) {
            try ListingOffer.Step(Self.record(.decline, nil), on: Samples.bicycle(), answering: other)
        }
    }

    @Test("A step on another listing, or on one with no price, isn't allowed")
    func otherListing() {
        var elsewhere = Self.made
        elsewhere.listingID = .sample("bike-2")
        #expect(throws: ListingsError.notAllowed) {
            try ListingOffer.Step(Self.record(.decline, nil), on: Samples.bicycle(), answering: elsewhere)
        }
        let tandem = ListingOffer.Step.make(Self.offerID, listing: .sample("bike-2"), amount: 400, currencyCode: "EUR")
        #expect(throws: ListingsError.notAllowed) {
            try MessageRecord.Offer(tandem, on: Samples.bicycle())
        }
        #expect(throws: ListingsError.notAllowed) {
            try ListingOffer.Step(Self.record(.make, 400), on: Samples.bicycle(pricing: nil))
        }
    }

    @Test("A counter of nothing above zero is refused as the amount")
    func counterOfNothing() {
        #expect(throws: ListingsError.invalidAmount) {
            try MessageRecord.Offer(.respond(Self.offerID, .counter(0)), on: Samples.bicycle(), answering: Self.made)
        }
    }
}
