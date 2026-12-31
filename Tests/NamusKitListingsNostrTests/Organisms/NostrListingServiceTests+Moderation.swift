import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// The operator's word on listings, read through NamusKitModerationNostr's operator feed: the coarse word it put on a
/// listing's address is the listing's decision, with no reason, and with what the person blocks, the policy decides
/// which listings a search shows, and which of other people's a read by address finds. Without moderation, a listing
/// shows as its owner published it.
extension NostrListingServiceTests {
    /// A search for the samples' vehicles around the square, where the seller's bicycle is.
    static var aroundTheSquare: ListingQuery {
        ListingQuery(categoryID: Samples.vehicles, area: .around(Samples.square, radius: .meters(2_000)))
    }

    @Test("The operator's removal takes the person's listing down, with no reason, and keeps it out of searches")
    func operatorsRemovalTakesTheListingDown() async throws {
        let operatorFeed = await OperatorFixture(market: market, labels: [
            try OperatorFixture.label("removed", on: Samples.listingID)
        ])
        let service = market.service(moderation: operatorFeed.moderation)
        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        let serving = await operatorFeed.start(following: [listing.reportSubject])
        #expect(await eventually { await !operatorFeed.feed.labels(for: listing.reportSubject).isEmpty })

        let own = try await service.ownListings(page: nil).listings
        let found = try await service.search(Self.aroundTheSquare, page: nil).listings

        #expect(listing.id == Samples.listingID)
        #expect(own.map(\.state) == [.removed])
        #expect(own.first?.moderation == ListingModeration(
            decision: ModerationDecision(outcome: .removed, decisionDate: Samples.now.addingTimeInterval(-60))
        ))
        #expect(found.isEmpty)
        await operatorFeed.stop(serving)
    }

    @Test("A listing behind the operator's warning shows to others with it, searched and read, and is restricted")
    func operatorsWarningRestrictsTheListing() async throws {
        let operatorFeed = await OperatorFixture(market: market, labels: [
            try OperatorFixture.label("warning", on: Samples.listingID, age: 30)
        ])
        let service = market.service(moderation: operatorFeed.moderation)
        let buyers = market.service(signer: LocalSigner(Samples.buyer), moderation: operatorFeed.moderation)
        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        let serving = await operatorFeed.start(following: [listing.reportSubject])
        #expect(await eventually { await !operatorFeed.feed.labels(for: listing.reportSubject).isEmpty })

        let found = try await buyers.search(Self.aroundTheSquare, page: nil).listings
        let read = try await buyers.listing(listing.id)

        #expect(found.map(\.id) == [listing.id])
        #expect(found.first?.warning == ContentWarning(source: .operator))
        #expect(read.state == .live)
        #expect(read.warning == ContentWarning(source: .operator))
        #expect(read.moderation == ListingModeration(
            decision: ModerationDecision(outcome: .restricted, decisionDate: Samples.now.addingTimeInterval(-30))
        ))
        await operatorFeed.stop(serving)
    }

    @Test("A listing the operator holds is left out of searches, and its owner sees it restricted")
    func operatorsHoldKeepsTheListingOutOfSearches() async throws {
        let operatorFeed = await OperatorFixture(market: market, labels: [
            try OperatorFixture.label("held", on: Samples.listingID)
        ])
        let service = market.service(moderation: operatorFeed.moderation)
        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        let serving = await operatorFeed.start(following: [listing.reportSubject])
        #expect(await eventually { await !operatorFeed.feed.labels(for: listing.reportSubject).isEmpty })

        let own = try await service.ownListings(page: nil).listings
        let found = try await service.search(Self.aroundTheSquare, page: nil).listings

        #expect(found.isEmpty)
        #expect(own.map(\.state) == [.live])
        #expect(own.first?.moderation?.decision.outcome == .restricted)
        #expect(own.first?.moderation?.decision.reasons == [])
        await operatorFeed.stop(serving)
    }

    @Test(
        "The person reads their own listing by its address with the operator's word on it, and no warning before it",
        arguments: [
            ("removed", Listing.State.removed, ModerationDecision.Outcome.removed),
            ("held", .live, .restricted),
            ("warning", .live, .restricted)
        ]
    )
    func ownListingReadWithTheOperatorsWord(
        _ value: String,
        _ state: Listing.State,
        _ outcome: ModerationDecision.Outcome
    ) async throws {
        let operatorFeed = await OperatorFixture(market: market, labels: [
            try OperatorFixture.label(value, on: Samples.listingID)
        ])
        let service = market.service(moderation: operatorFeed.moderation)
        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        let serving = await operatorFeed.start(following: [listing.reportSubject])
        #expect(await eventually { await !operatorFeed.feed.labels(for: listing.reportSubject).isEmpty })

        let read = try await service.listing(listing.id)

        #expect(read.id == Samples.listingID)
        #expect(read.state == state)
        #expect(read.moderation == ListingModeration(
            decision: ModerationDecision(outcome: outcome, decisionDate: Samples.now.addingTimeInterval(-60))
        ))
        #expect(read.warning == nil)
        await operatorFeed.stop(serving)
    }

    @Test("With the person's blocks alone, a blocked seller's listings stay out of searches, and none has a decision")
    func blocksAloneHideABlockedSeller() async throws {
        let theirs = try await market.service(signer: LocalSigner(Samples.buyer))
            .create(in: Samples.bicycles, Samples.content(), key: .sample("their-write"))
        let snapshot = BlockList.Snapshot(
            items: [.person(Samples.person(Samples.buyer)): Samples.now], updatedDate: Samples.now
        )
        let blocks = try await BlockList.reader(from: InMemoryBlockListStore(snapshot))
        let service = market.service(moderation: .init(policy: OperatorFixture.policy, blocks: blocks))
        let mine = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)

        let found = try await service.search(Self.aroundTheSquare, page: nil).listings

        #expect(found.map(\.id) == [mine.id])
        #expect(try await service.listing(mine.id).moderation == nil)
        await #expect(throws: ListingsError.notFound) { try await service.listing(theirs.id) }
    }

    @Test("Without moderation, a listing shows as its owner published it")
    func withoutModerationAListingShowsAsPublished() async throws {
        let service = market.service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write).id

        let listing = try await service.listing(id)

        #expect(listing.state == .live)
        #expect(listing.moderation == nil)
        #expect(listing.warning == nil)
    }
}
