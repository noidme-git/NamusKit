import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// Time changes the snapshot on the centre's clock, with no word from the backend: offers lapse, listings expire,
/// and a placement's end takes the sponsored mark away, each when its date comes.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterTimeTests {
    @Test("An open offer expires when its date comes, without a refresh")
    func offerExpires() async throws {
        let offer = ListingOffer(
            id: .sample("offer-1"),
            listingID: Samples.bicycle().id,
            buyer: Samples.buyer,
            seller: Samples.seller,
            currencyCode: "EUR",
            opening: ListingOffer.Round(amount: 400, side: .buyer, date: Samples.hour(-1)),
            state: .made,
            expirationDate: Samples.hour(2),
            modificationDate: Samples.hour(-1)
        )
        let fixture = CenterFixture(listings: [Samples.bicycle()], offers: [offer])
        try await fixture.start()
        let requests = await fixture.service.requests.count
        #expect(await fixture.center.snapshot.offers.first?.state == .made)

        await fixture.clock.waitForSleepers(count: 1)
        fixture.clock.advance(by: .seconds(2 * 3_600))
        #expect(await eventually { await fixture.center.snapshot.offers.first?.state == .expired })
        #expect(await fixture.service.requests.count == requests)
    }

    @Test("A sponsored listing stops being sponsored when its paid placement ends, without a refresh")
    func sponsoredEnds() async throws {
        let listing = Samples.bicycle(placements: [Samples.placement(endDate: Samples.hour(3))])
        let fixture = CenterFixture(listings: [listing])
        try await fixture.start()
        let shown = try #require(await fixture.center.snapshot.ownListings.first)
        #expect(shown.isSponsored(at: fixture.clock.date))

        var snapshots = fixture.center.snapshots().makeAsyncIterator()
        _ = await snapshots.next()
        await fixture.clock.waitForSleepers(count: 1)
        fixture.clock.advance(by: .seconds(3 * 3_600))
        let next = try #require(await snapshots.next())
        let ended = try #require(next.ownListings.first)
        #expect(ended.placements.first?.state == .ended)
        #expect(ended.isSponsored(at: fixture.clock.date) == false)
    }

    @Test("A listing whose paid placement starts later becomes sponsored then, in a new snapshot")
    func sponsoredStarts() async throws {
        let listing = Samples.bicycle(placements: [Samples.placement(startDate: Samples.hour(1))])
        let fixture = CenterFixture(listings: [listing])
        try await fixture.start()
        var snapshots = fixture.center.snapshots().makeAsyncIterator()
        let before = try #require(await snapshots.next()?.ownListings.first)
        #expect(before.isSponsored(at: fixture.clock.date) == false)

        await fixture.clock.waitForSleepers(count: 1)
        fixture.clock.advance(by: .seconds(3_600))
        let started = try #require(await snapshots.next()?.ownListings.first)
        #expect(started.isSponsored(at: fixture.clock.date))
    }

    @Test("""
        An answer to a counter dated further ahead than two clocks may differ is offered once this phone's clock \
        reaches it, in a new snapshot
        """)
    func answersComeWhenAllowed() async throws {
        let offerID = ListingOffer.ID.sample("offer-1")
        let make = ListingOffer.Step.make(offerID, listing: Samples.bicycle().id, amount: 400, currencyCode: "EUR")
        let fixture = CenterFixture(account: Samples.buyer, listings: [Samples.bicycle()])
        try await fixture.start()
        try await fixture.center.receive(make, from: Samples.buyer, at: Samples.hour(-3))
        // The seller's phone runs 6 minutes ahead: its counter is dated a minute past what the clocks may differ by.
        let countered = try await fixture.center.receive(
            .respond(offerID, .counter(430)), from: Samples.seller, at: Samples.now.addingTimeInterval(6 * 60)
        )
        let negotiation = ListingOffer.Negotiation.standard
        #expect(negotiation.responses(to: countered, by: Samples.buyer, at: fixture.clock.date).isEmpty)

        var snapshots = fixture.center.snapshots().makeAsyncIterator()
        _ = await snapshots.next()
        await fixture.clock.waitForSleepers(count: 1)
        #expect(fixture.clock.pendingWaits == [.seconds(60)])
        fixture.clock.advance(by: .seconds(60))
        let offer = try #require(await snapshots.next()?.offers.first)
        #expect(negotiation.responses(to: offer, by: Samples.buyer, at: fixture.clock.date) == [
            .counter, .accept, .decline
        ])
    }

    @Test("A live listing expires when its date comes, and a renewal is then among its owner's moves")
    func listingExpires() async throws {
        let listing = Samples.bicycle(expirationDate: Samples.day(1))
        let fixture = CenterFixture(listings: [listing])
        try await fixture.start()

        await fixture.clock.waitForSleepers(count: 1)
        fixture.clock.advance(by: .seconds(86_400))
        #expect(await eventually { await fixture.center.snapshot.ownListings.first?.state == .expired })
        #expect(await fixture.center.ownerMoves(for: listing.id).contains(.renew))
    }

    @Test("The moves time made while the app was closed are applied at the next start")
    func timeMovesWhileClosed() async throws {
        let listing = Samples.bicycle(expirationDate: Samples.day(1))
        let fixture = CenterFixture(listings: [listing])
        try await fixture.start()
        await fixture.center.stop()
        fixture.clock.advance(by: .seconds(2 * 86_400))

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.snapshot.ownListings.first?.state == .expired)
    }
}
