import Foundation
import NamusKitCore
import NamusKitListings
import Testing

/// The marketplace's rules for offers: who may make one and on what, whose turn it is, and how each answer changes it.
struct OfferNegotiationTests {
    typealias Negotiation = ListingOffer.Negotiation

    /// A step making the offer `offer-1` of `amount` in `currencyCode` on the sample bicycle.
    static func make(_ amount: Decimal, currencyCode: String = "EUR", listing: String = "bike-1") -> ListingOffer.Step {
        .make(.sample("offer-1"), listing: .sample(listing), amount: amount, currencyCode: currencyCode)
    }

    /// A step answering the offer `offer-1` with `response`.
    static func respond(_ response: ListingOffer.Response, to id: String = "offer-1") -> ListingOffer.Step {
        .respond(.sample(id), response)
    }

    /// Another open offer, `id`, by `buyer` on the listing `listing`.
    static func openOffer(
        _ id: String,
        by buyer: PersonID = Samples.buyer,
        on listing: String = "bike-1",
        state: ListingOffer.State = .made,
        expirationDate: Date? = nil
    ) -> ListingOffer {
        ListingOffer(
            id: .sample(id),
            listingID: .sample(listing),
            buyer: buyer,
            seller: Samples.seller,
            currencyCode: "EUR",
            opening: .init(amount: 380, side: .buyer, date: Samples.day(-2)),
            state: state,
            expirationDate: expirationDate,
            modificationDate: Samples.day(-2)
        )
    }

    /// `step` by `person` on `offer` under `negotiation`, for the sample bicycle, now.
    static func apply(
        _ step: ListingOffer.Step,
        by person: PersonID,
        to offer: ListingOffer? = nil,
        under negotiation: Negotiation = .standard,
        listing: Listing = Samples.bicycle(),
        openOffers: [ListingOffer] = []
    ) throws(ListingsError) -> ListingOffer {
        try negotiation.applying(
            step, by: person, listing: listing, offer: offer, openOffers: openOffers, at: Samples.now
        )
    }

    @Test("A make opens an offer to the listing's owner, the buyer's round first, until the answer window ends")
    func make() throws {
        let daily = Negotiation(answerWindow: .seconds(86_400))
        let opened = try Self.apply(Self.make(400), by: Samples.buyer, under: daily)
        #expect(opened == ListingOffer(
            id: .sample("offer-1"),
            listingID: .sample("bike-1"),
            buyer: Samples.buyer,
            seller: Samples.seller,
            currencyCode: "EUR",
            opening: .init(amount: 400, side: .buyer, date: Samples.now),
            state: .made,
            expirationDate: Samples.day(1),
            modificationDate: Samples.now
        ))
        #expect(try Self.apply(Self.make(400), by: Samples.buyer).expirationDate == nil)
    }

    @Test("A make on one's own listing, one not live, one without a price or at a fixed price isn't allowed")
    func makeNotAllowed() {
        let lapsed = Samples.bicycle(expirationDate: Samples.day(-1))
        var unpriced = Samples.bicycle()
        unpriced.content.pricing = nil
        func refused(
            _ listing: Listing,
            by person: PersonID = Samples.buyer,
            step: ListingOffer.Step = Self.make(400),
            sourceLocation: SourceLocation = #_sourceLocation
        ) {
            #expect(throws: ListingsError.notAllowed, sourceLocation: sourceLocation) {
                try Self.apply(step, by: person, listing: listing)
            }
        }
        refused(Samples.bicycle(), by: Samples.seller)
        refused(Samples.bicycle(state: .paused))
        refused(lapsed)
        refused(unpriced)
        refused(Samples.bicycle(isNegotiable: false))
        refused(Samples.bicycle(), step: Self.make(400, listing: "bike-2"))
    }

    @Test("A marketplace may take offers at a fixed price")
    func fixedPriceAllowed() throws {
        let anyPrice = Negotiation(requiresNegotiablePrice: false)
        let opened = try Self.apply(
            Self.make(400), by: Samples.buyer, under: anyPrice, listing: Samples.bicycle(isNegotiable: false)
        )
        #expect(opened.state == .made)
    }

    @Test("A make's amount is above zero and in the listing's currency", arguments: [
        (Decimal(0), "EUR"), (Decimal(-1), "EUR"), (Decimal(400), "USD")
    ])
    func makeAmount(amount: Decimal, currencyCode: String) {
        #expect(throws: ListingsError.invalidAmount) {
            try Self.apply(Self.make(amount, currencyCode: currencyCode), by: Samples.buyer)
        }
    }

    @Test("A buyer with as many open offers on the listing as the marketplace allows can't make another")
    func openOffersLimit() throws {
        #expect(throws: ListingsError.limitReached) {
            try Self.apply(Self.make(400), by: Samples.buyer, openOffers: [Self.openOffer("offer-0")])
        }
        let uncounted = [
            Self.openOffer("offer-0", state: .declined),
            Self.openOffer("offer-0", expirationDate: Samples.hour(-1)),
            Self.openOffer("offer-0", by: Samples.otherBuyer),
            Self.openOffer("offer-0", on: "bike-2")
        ]
        for other in uncounted {
            #expect(try Self.apply(Self.make(400), by: Samples.buyer, openOffers: [other]).state == .made)
        }
        let two = Negotiation(openOffersPerBuyer: 2)
        #expect(try Self.apply(Self.make(400), by: Samples.buyer, under: two, openOffers: [Self.openOffer("offer-0")])
            .state == .made)
        let unlimited = Negotiation(openOffersPerBuyer: nil)
        let many = (0..<5).map { Self.openOffer("offer-0\($0)") }
        #expect(try Self.apply(Self.make(400), by: Samples.buyer, under: unlimited, openOffers: many).state == .made)
    }

    @Test("A make for an offer that's already there is a duplicate")
    func duplicateMake() {
        #expect(throws: ListingsError.duplicate) {
            try Self.apply(Self.make(400), by: Samples.buyer, to: OfferTests.offer())
        }
    }

    @Test("Whether an offer may be made says so before the amount is known")
    func canMakeOffer() {
        let standard = Negotiation.standard
        #expect(standard.canMakeOffer(on: Samples.bicycle(), by: Samples.buyer, openOffers: [], at: Samples.now))
        #expect(standard.canMakeOffer(on: Samples.bicycle(), by: Samples.seller, openOffers: [], at: Samples.now)
            == false)
        #expect(standard.canMakeOffer(
            on: Samples.bicycle(isNegotiable: false), by: Samples.buyer, openOffers: [], at: Samples.now
        ) == false)
        #expect(standard.canMakeOffer(
            on: Samples.bicycle(), by: Samples.buyer, openOffers: [Self.openOffer("offer-0")], at: Samples.now
        ) == false)
    }

    @Test("The side whose turn it is counters; the other side can't answer its own round")
    func turns() throws {
        let made = OfferTests.offer()
        for response in [ListingOffer.Response.counter(420), .accept, .decline] {
            #expect(throws: ListingsError.notAllowed) {
                try Self.apply(Self.respond(response), by: Samples.buyer, to: made)
            }
        }
        let window = Negotiation(answerWindow: .seconds(3_600))
        let countered = try Self.apply(Self.respond(.counter(430)), by: Samples.seller, to: made, under: window)
        #expect(countered.rounds == made.rounds + [ListingOffer.Round(amount: 430, side: .seller, date: Samples.now)])
        #expect(countered.state == .countered)
        #expect(countered.expirationDate == Samples.hour(1))
        #expect(countered.modificationDate == Samples.now)
        #expect(throws: ListingsError.notAllowed) {
            try Self.apply(Self.respond(.counter(440)), by: Samples.seller, to: countered)
        }
    }

    @Test("A counter must be above zero and differ from the latest amount")
    func counterAmount() {
        for amount in [Decimal(400), 0, -10] {
            #expect(throws: ListingsError.invalidAmount) {
                try Self.apply(Self.respond(.counter(amount)), by: Samples.seller, to: OfferTests.offer())
            }
        }
    }

    @Test("A counter past the most rounds is limitReached, and isn't offered")
    func maximumRounds() {
        let twoRounds = Negotiation(maximumRounds: 2)
        let countered = OfferTests.offer(counters: [OfferTests.sellersCounter], state: .countered)
        #expect(throws: ListingsError.limitReached) {
            try Self.apply(Self.respond(.counter(415)), by: Samples.buyer, to: countered, under: twoRounds)
        }
        #expect(twoRounds.responses(to: countered, by: Samples.buyer, at: Samples.now) == [.accept, .decline])
        #expect(Negotiation.standard.responses(to: countered, by: Samples.buyer, at: Samples.now)
            == [.counter, .accept, .decline])
    }

    @Test("The side whose turn it is accepts or declines; the side of the latest round withdraws")
    func answers() throws {
        let made = OfferTests.offer()
        #expect(try Self.apply(Self.respond(.accept), by: Samples.seller, to: made).state == .accepted)
        #expect(try Self.apply(Self.respond(.decline), by: Samples.seller, to: made).state == .declined)
        let withdrawn = try Self.apply(Self.respond(.withdraw), by: Samples.buyer, to: made)
        #expect(withdrawn.state == .withdrawn)
        #expect(withdrawn.rounds == made.rounds)
        #expect(withdrawn.modificationDate == Samples.now)
        #expect(throws: ListingsError.notAllowed) {
            try Self.apply(Self.respond(.withdraw), by: Samples.seller, to: made)
        }
    }

    @Test("A step after the offer's expiration is expired; one on a closed offer isn't allowed")
    func closedOffers() {
        let lapsed = OfferTests.offer(expirationDate: Samples.hour(-1))
        #expect(throws: ListingsError.expired) {
            try Self.apply(Self.respond(.accept), by: Samples.seller, to: lapsed)
        }
        for state in [ListingOffer.State.accepted, .declined, .withdrawn] {
            #expect(throws: ListingsError.notAllowed) {
                try Self.apply(Self.respond(.accept), by: Samples.seller, to: OfferTests.offer(state: state))
            }
        }
    }

    @Test("A step on no offer, another offer, another listing's offer, or by someone not in it, is refused")
    func strangers() {
        #expect(throws: ListingsError.notFound) {
            try Self.apply(Self.respond(.accept), by: Samples.seller)
        }
        #expect(throws: ListingsError.notFound) {
            try Self.apply(Self.respond(.accept, to: "offer-2"), by: Samples.seller, to: OfferTests.offer())
        }
        #expect(throws: ListingsError.notAllowed) {
            try Self.apply(Self.respond(.accept), by: Samples.seller, to: Self.openOffer("offer-1", on: "bike-2"))
        }
        #expect(throws: ListingsError.notAllowed) {
            try Self.apply(Self.respond(.accept), by: Samples.stranger, to: OfferTests.offer())
        }
    }

    @Test("Each side is offered the answers it may give, and nobody any once the offer is closed")
    func responses() {
        let standard = Negotiation.standard
        let made = OfferTests.offer()
        #expect(standard.responses(to: made, by: Samples.seller, at: Samples.now) == [.counter, .accept, .decline])
        #expect(standard.responses(to: made, by: Samples.buyer, at: Samples.now) == [.withdraw])
        #expect(standard.responses(to: made, by: Samples.stranger, at: Samples.now).isEmpty)
        #expect(standard.responses(to: OfferTests.offer(state: .accepted), by: Samples.seller, at: Samples.now).isEmpty)
        let lapsed = OfferTests.offer(expirationDate: Samples.hour(-1))
        #expect(standard.responses(to: lapsed, by: Samples.seller, at: Samples.now).isEmpty)
    }

    @Test("The same step on the same offer at the same moment gives the same offer")
    func deterministic() throws {
        let made = OfferTests.offer()
        #expect(try Self.apply(Self.respond(.counter(430)), by: Samples.seller, to: made)
            == Self.apply(Self.respond(.counter(430)), by: Samples.seller, to: made))
        #expect(try Self.apply(Self.make(400), by: Samples.buyer) == Self.apply(Self.make(400), by: Samples.buyer))
    }
}

// MARK: - Two clocks

extension OfferNegotiationTests {
    @Test("""
        An answer dated before the offer's last change by more than the clock tolerance is refused, and none is \
        offered then; one within it is taken
        """)
    func answerBeforeLastChange() throws {
        let made = OfferTests.offer()
        let lastChange = made.modificationDate
        func accepting(
            at date: Date,
            under negotiation: Negotiation = .standard
        ) throws(ListingsError) -> ListingOffer {
            try negotiation.applying(
                Self.respond(.accept), by: Samples.seller, listing: Samples.bicycle(), offer: made, openOffers: [],
                at: date
            )
        }
        let within = lastChange.addingTimeInterval(-299)
        let past = lastChange.addingTimeInterval(-301)
        #expect(try accepting(at: within).state == .accepted)
        #expect(try accepting(at: within).modificationDate == within)
        #expect(throws: ListingsError.notAllowed) { try accepting(at: past) }
        #expect(Negotiation.standard.responses(to: made, by: Samples.seller, at: past).isEmpty)
        #expect(Negotiation.standard.responses(to: made, by: Samples.buyer, at: past).isEmpty)

        let strict = Negotiation(clockTolerance: .zero)
        #expect(try accepting(at: lastChange, under: strict).state == .accepted)
        #expect(throws: ListingsError.notAllowed) {
            try accepting(at: lastChange.addingTimeInterval(-1), under: strict)
        }
        let lenient = Negotiation(clockTolerance: .seconds(3_600))
        #expect(try accepting(at: past, under: lenient).state == .accepted)
    }
}
