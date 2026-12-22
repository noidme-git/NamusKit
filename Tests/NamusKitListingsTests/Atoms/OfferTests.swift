import Foundation
import NamusKitListings
import Testing

/// An offer's rounds, its state as time passes, whose turn it is, and the sides of the people in it.
struct OfferTests {
    /// An offer of 400 euros for the sample bicycle, made an hour ago, with these counteroffers after it.
    static func offer(
        counters: [ListingOffer.Round] = [],
        state: ListingOffer.State = .made,
        expirationDate: Date? = nil
    ) -> ListingOffer {
        ListingOffer(
            id: .sample("offer-1"),
            listingID: .sample("bike-1"),
            buyer: Samples.buyer,
            seller: Samples.seller,
            currencyCode: "EUR",
            opening: ListingOffer.Round(amount: 400, side: .buyer, date: Samples.hour(-1)),
            counters: counters,
            state: state,
            expirationDate: expirationDate,
            modificationDate: Samples.hour(-1)
        )
    }

    /// The seller's counteroffer of 430 euros, half an hour ago.
    static let sellersCounter = ListingOffer.Round(
        amount: 430, side: .seller, date: Samples.now.addingTimeInterval(-1_800)
    )

    @Test("An offer's rounds are the opening one and the counteroffers after it, and the latest is the last")
    func rounds() {
        let opened = Self.offer()
        #expect(opened.rounds.map(\.amount) == [400])
        #expect(opened.latest.amount == 400)
        let countered = Self.offer(counters: [Self.sellersCounter], state: .countered)
        #expect(countered.rounds.map(\.amount) == [400, 430])
        #expect(countered.latest == Self.sellersCounter)
    }

    @Test("An open offer expires once its expiration date passes; a closed one keeps its state")
    func stateAtADate() {
        let made = Self.offer(expirationDate: Samples.hour(1))
        #expect(made.state(at: Samples.now) == .made)
        #expect(made.state(at: Samples.hour(1)) == .expired)
        #expect(made.state(at: Samples.day(2)) == .expired)
        let countered = Self.offer(counters: [Self.sellersCounter], state: .countered, expirationDate: Samples.hour(1))
        #expect(countered.state(at: Samples.hour(2)) == .expired)
        for closed in [ListingOffer.State.accepted, .declined, .withdrawn] {
            #expect(Self.offer(state: closed, expirationDate: Samples.hour(1)).state(at: Samples.day(2)) == closed)
        }
        #expect(Self.offer().state(at: Samples.day(400)) == .made)
    }

    @Test("An offer is open while it's made or countered and hasn't expired")
    func isOpen() {
        #expect(Self.offer().isOpen(at: Samples.now))
        #expect(Self.offer(counters: [Self.sellersCounter], state: .countered).isOpen(at: Samples.now))
        #expect(Self.offer(expirationDate: Samples.now).isOpen(at: Samples.now) == false)
        for closed in [ListingOffer.State.accepted, .declined, .withdrawn, .expired] {
            #expect(Self.offer(state: closed).isOpen(at: Samples.now) == false, "\(closed)")
        }
    }

    @Test("An offer waits for the side that didn't name the latest amount, and for nobody once it's closed")
    func turn() {
        #expect(Self.offer().turn(at: Samples.now) == .seller)
        #expect(Self.offer(counters: [Self.sellersCounter], state: .countered).turn(at: Samples.now) == .buyer)
        #expect(Self.offer(state: .accepted).turn(at: Samples.now) == nil)
        #expect(Self.offer(expirationDate: Samples.now).turn(at: Samples.now) == nil)
    }

    @Test("The buyer and the seller each have a side, and nobody else has one")
    func sides() {
        let offer = Self.offer()
        #expect(offer.side(of: Samples.buyer) == .buyer)
        #expect(offer.side(of: Samples.seller) == .seller)
        #expect(offer.side(of: Samples.stranger) == nil)
    }

    @Test("Each answer has its kind, without its amount")
    func responseKinds() {
        let kinds: [(ListingOffer.Response, ListingOffer.Response.Kind)] = [
            (.counter(420), .counter), (.accept, .accept), (.decline, .decline), (.withdraw, .withdraw)
        ]
        #expect(Set(kinds.map(\.1)) == Set(ListingOffer.Response.Kind.allCases))
        for (response, kind) in kinds {
            #expect(response.kind == kind)
        }
    }

    @Test("A step names the offer it makes or answers")
    func stepNamesItsOffer() {
        let id = ListingOffer.ID.sample("offer-1")
        #expect(ListingOffer.Step.make(id, listing: .sample("bike-1"), amount: 400, currencyCode: "EUR").offerID == id)
        #expect(ListingOffer.Step.respond(id, .accept).offerID == id)
    }

    @Test("An offer with no rounds doesn't decode")
    func emptyRoundsDoNotDecode() throws {
        let data = try JSONEncoder().encode(Self.offer())
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["rounds"] = [Any]()
        let emptied = try JSONSerialization.data(withJSONObject: object)
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ListingOffer.self, from: emptied)
        }
        guard case .dataCorrupted? = error else {
            Issue.record("Expected corrupted data, got \(String(describing: error))")
            return
        }
    }
}
