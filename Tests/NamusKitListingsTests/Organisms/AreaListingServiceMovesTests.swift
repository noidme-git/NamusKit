import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitPlaces
import Testing

/// The owner's moves on a listing that's an area post: pausing withdraws it and the journal keeps it, resuming and
/// renewing publish it again, and closing publishes it as sold or withdraws it.
@Suite(.timeLimit(.minutes(1)))
struct AreaListingServiceMovesTests {
    /// A fixture with the seller's bicycle posted at the samples' moment, under the change "write-1".
    static func posted() async throws -> (fixture: AreaListingFixture, listing: Listing) {
        let fixture = AreaListingFixture()
        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        return (fixture, listing)
    }

    /// The withdrawals the area was asked to make, in order.
    static func withdrawals(of area: InMemoryAreaPostService<Listing>) async -> [Set<AreaPost<Listing>.Target>] {
        await area.requests.compactMap { request in
            guard case .withdraw(let targets, _) = request else { return nil }
            return targets
        }
    }

    @Test("Pausing withdraws the post and keeps the listing; resuming publishes it again as it was")
    func pauseWithdrawsResumeRestores() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))

        let paused = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))

        #expect(paused.state == .paused)
        #expect(paused.content == listing.content)
        #expect(await fixture.area.posts.isEmpty)
        #expect(await Self.withdrawals(of: fixture.area) == [[.address(.sample(listing.id.rawValue))]])

        fixture.clock.advance(by: .seconds(86_400))
        let resumed = try await fixture.service.apply(.resume, to: listing.id, closing: nil, key: .sample("write-3"))

        #expect(resumed.state == .live)
        #expect(resumed.id == listing.id)
        #expect(resumed.content == listing.content)
        #expect(resumed.postedDate == Samples.now)
        #expect(resumed.expirationDate == Samples.day(30))
        #expect(await fixture.area.posts.map(\.creationDate) == [Samples.day(2)])
    }

    @Test("A listing paused until past its expiry resumes as expired, and nothing is published")
    func resumeAfterExpiryIsExpired() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))
        _ = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))
        fixture.clock.advance(by: .seconds(40 * 86_400))

        let resumed = try await fixture.service.apply(.resume, to: listing.id, closing: nil, key: .sample("write-3"))

        #expect(resumed.state == .expired)
        #expect(await fixture.area.posts.isEmpty)
    }

    @Test("Closing with a deal publishes the listing as sold for 7 days, saying nothing of who bought it")
    func soldRepublishesShortExpiry() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(2 * 86_400))
        let deal = Listing.Closing(outcome: .completed, counterparty: Samples.buyer, closedDate: Samples.day(2))

        let sold = try await fixture.service.apply(.close, to: listing.id, closing: deal, key: .sample("write-2"))

        #expect(sold.state == .closed)
        #expect(sold.closing == deal)
        #expect(sold.expirationDate == Samples.day(9))
        #expect(sold.postedDate == Samples.now)
        let post = try #require(await fixture.area.posts.first)
        #expect(post.expirationDate == Samples.day(9))
        #expect(post.body.closing == Listing.Closing(outcome: .completed, closedDate: Samples.day(2)))
        #expect(try await fixture.service.listing(listing.id).state == .closed)
    }

    @Test("Closing without a deal withdraws the post")
    func withdrawnCloses() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))

        let closed = try await fixture.service.apply(.close, to: listing.id, closing: nil, key: .sample("write-2"))

        #expect(closed.state == .closed)
        #expect(closed.closing?.outcome == .withdrawn)
        #expect(closed.closing?.closedDate == Samples.day(1))
        #expect(await fixture.area.posts.isEmpty)
        #expect(await Self.withdrawals(of: fixture.area).count == 1)
    }

    @Test("Renewing an expired listing publishes it for another 30 days, keeping the date it was first posted")
    func renewExtends() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(31 * 86_400))
        #expect(await fixture.area.posts.isEmpty)

        let renewed = try await fixture.service.apply(.renew, to: listing.id, closing: nil, key: .sample("write-2"))

        #expect(renewed.state == .live)
        #expect(renewed.expirationDate == Samples.day(61))
        #expect(renewed.postedDate == Samples.now)
        #expect(await fixture.area.posts.map(\.expirationDate) == [Samples.day(61)])
    }

    @Test("Appeals aren't the area's, and the moderators' and time's moves aren't the owner's")
    func movesNotHere() async throws {
        let (fixture, listing) = try await Self.posted()

        await #expect(throws: ListingsError.unsupported) {
            try await fixture.service.apply(.appeal, to: listing.id, closing: nil, key: .sample("write-2"))
        }
        for move in [Listing.Move.approve, .reject, .remove, .reinstate, .expire, .edit] {
            await #expect(throws: ListingsError.notAllowed) {
                try await fixture.service.apply(move, to: listing.id, closing: nil, key: .sample("write-3"))
            }
        }
    }

    @Test("A move its state doesn't allow is refused, and a move sent again gets its first answer")
    func refusedAndRepeated() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))
        let paused = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))

        let repeated = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))
        #expect(repeated == paused)
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-3"))
        }
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.service.apply(.renew, to: listing.id, closing: nil, key: .sample("write-4"))
        }
        #expect(await Self.withdrawals(of: fixture.area).count == 1)
    }

    @Test("Someone else's listing can't be moved")
    func someoneElsesNotAllowed() async {
        let fixture = AreaListingFixture(posts: [AreaListingFixture.post(1)])
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.service.apply(
                .pause,
                to: .sample("other-address-1"),
                closing: nil,
                key: .sample("write-1")
            )
        }
    }

    @Test("Deleting withdraws the post and forgets the listing; deleting it again changes nothing")
    func deleteWithdrawsAndForgets() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))

        try await fixture.service.delete(listing.id, key: .sample("write-2"))
        try await fixture.service.delete(listing.id, key: .sample("write-2"))

        #expect(await fixture.area.posts.isEmpty)
        #expect(try await fixture.service.ownListings(page: nil).listings.isEmpty)
        await #expect(throws: ListingsError.notFound) {
            try await fixture.service.apply(.resume, to: listing.id, closing: nil, key: .sample("write-3"))
        }
    }
}
