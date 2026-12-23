import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// Steps of an offer that a conversation carries: the centre works out the offer from them through the negotiation,
/// so the buyer's and the seller's phones that see the same steps hold the same offer.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterOffersTests {
    static let offerID = ListingOffer.ID.sample("offer-1")
    static let make = ListingOffer.Step.make(offerID, listing: Samples.bicycle().id, amount: 400, currencyCode: "EUR")
    static let counter = ListingOffer.Step.respond(offerID, .counter(430))
    static let accept = ListingOffer.Step.respond(offerID, .accept)

    @Test("A make from a conversation opens an offer on the person's listing, dated as the step")
    func makeFromConversation() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        let offer = try await fixture.center.receive(Self.make, from: Samples.buyer, at: Samples.hour(-2))
        #expect(offer.state == .made)
        #expect(offer.buyer == Samples.buyer)
        #expect(offer.latest == ListingOffer.Round(amount: 400, side: .buyer, date: Samples.hour(-2)))
        #expect(await fixture.center.snapshot.offers == [offer])
    }

    @Test("A make that arrives after its answer window closed shows as expired at once")
    func lateMakeShowsExpired() async throws {
        let policy = ListingCenter.Policy(negotiation: ListingOffer.Negotiation(answerWindow: .seconds(3_600)))
        let fixture = CenterFixture(listings: [Samples.bicycle()], policy: policy)
        try await fixture.start()
        let offer = try await fixture.center.receive(Self.make, from: Samples.buyer, at: Samples.hour(-2))
        #expect(offer.state == .made)
        #expect(await fixture.center.snapshot.offers.map(\.state) == [.expired])
    }

    @Test("The buyer's and the seller's centres that take the same steps hold the same offer")
    func bothSidesAgree() async throws {
        let seller = CenterFixture(listings: [Samples.bicycle()])
        let buyer = CenterFixture(account: Samples.buyer, listings: [Samples.bicycle()])
        try await seller.start()
        try await buyer.start()
        let steps = [
            (Self.make, Samples.buyer, Samples.hour(-3)),
            (Self.counter, Samples.seller, Samples.hour(-2)),
            (Self.accept, Samples.buyer, Samples.hour(-1))
        ]
        for (step, person, date) in steps {
            try await seller.center.receive(step, from: person, at: date)
            try await buyer.center.receive(step, from: person, at: date)
        }
        let offer = try #require(await seller.center.snapshot.offers.first)
        #expect(offer.state == .accepted)
        #expect(offer.rounds.map(\.amount) == [400, 430])
        #expect(await buyer.center.snapshot.offers == [offer])
    }

    @Test("A step taken already, as when a message comes twice, gives back the offer as it stands")
    func repeatedStep() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        try await fixture.center.receive(Self.make, from: Samples.buyer, at: Samples.hour(-3))
        let countered = try await fixture.center.receive(Self.counter, from: Samples.seller, at: Samples.hour(-2))
        #expect(try await fixture.center.receive(Self.counter, from: Samples.seller, at: Samples.hour(-2)) == countered)
        #expect(try await fixture.center.receive(Self.make, from: Samples.buyer, at: Samples.hour(-3)) == countered)
        #expect(await fixture.center.snapshot.offers == [countered])
    }

    @Test("A step out of turn, or answering an offer not held, is refused and changes nothing")
    func refusedSteps() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        await #expect(throws: ListingsError.notFound) {
            try await fixture.center.receive(Self.accept, from: Samples.seller, at: Samples.hour(-1))
        }
        let made = try await fixture.center.receive(Self.make, from: Samples.buyer, at: Samples.hour(-3))
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.center.receive(Self.accept, from: Samples.buyer, at: Samples.hour(-1))
        }
        #expect(await fixture.center.snapshot.offers == [made])
    }

    @Test("""
        An answer dated before the offer's last change by more than two clocks may differ is refused on both sides, \
        so a late signature can't take a past turn; one just within it is taken on both
        """)
    func answerDatedBeforeLastChange() async throws {
        // The seller's phone runs 5 minutes and 1 second ahead of the buyer's: its counter is dated that far after
        // the buyer's now.
        let counterDate = Samples.now.addingTimeInterval(301)
        let seller = CenterFixture(listings: [Samples.bicycle()])
        let buyer = CenterFixture(account: Samples.buyer, listings: [Samples.bicycle()])
        for side in [seller, buyer] {
            try await side.start()
            try await side.center.receive(Self.make, from: Samples.buyer, at: Samples.hour(-3))
            try await side.center.receive(Self.counter, from: Samples.seller, at: counterDate)
        }
        let countered = try #require(await seller.center.snapshot.offers.first)

        await #expect(throws: ListingsError.notAllowed) {
            try await buyer.center.respond(to: Self.offerID, with: .accept)
        }
        await #expect(throws: ListingsError.notAllowed) {
            try await seller.center.receive(Self.accept, from: Samples.buyer, at: Samples.now)
        }
        #expect(await seller.center.snapshot.offers == [countered])
        await #expect(throws: ListingsError.notAllowed) {
            try await seller.center.receive(Self.accept, from: Samples.buyer, at: Samples.hour(-2))
        }

        // Two seconds later on the buyer's phone, the accept is 4 minutes 59 seconds before the counter: within.
        buyer.clock.advance(by: .seconds(2))
        _ = try await buyer.center.respond(to: Self.offerID, with: .accept)
        let accepted = try await seller.center.receive(
            Self.accept, from: Samples.buyer, at: Samples.now.addingTimeInterval(2)
        )
        #expect(accepted.state == .accepted)
    }

    @Test("An offer the person has no part in is refused")
    func notTheirs() async throws {
        let fixture = CenterFixture(account: Samples.stranger, listings: [Samples.bicycle()])
        try await fixture.start()
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.center.receive(Self.make, from: Samples.buyer, at: Samples.hour(-1))
        }
        #expect(await fixture.center.snapshot.offers.isEmpty)
    }
}
