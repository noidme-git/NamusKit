import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitModeration
import NamusKitPlaces
import Testing

// MARK: One listing, and the person's own

extension AreaListingServiceSearchTests {
    /// The marketplace's decisions: `decision` on the listing `id`, when it's among those asked about.
    static func decisions(
        _ decision: ListingModeration,
        for id: String,
        among ids: Set<Listing.ID>
    ) -> [Listing.ID: ListingModeration] {
        ids.filter { $0.rawValue == id }.reduce(into: [:]) { decisions, id in decisions[id] = decision }
    }

    @Test("A listing is read at its address, unless the person may not see it, with the marketplace's decision on it")
    func listingReadsTheAreaThenVisibilityThenModeration() async throws {
        let removal = ListingModeration(decision: ModerationDecision(outcome: .removed, decisionDate: Samples.now))
        let visibility = try await VisibilityFixture.visibility(labels: [
            VisibilityFixture.label("warning", on: "other-address-1"),
            VisibilityFixture.label("held", on: "other-address-2")
        ])
        let fixture = AreaListingFixture(
            posts: [
                AreaListingFixture.post(1),
                AreaListingFixture.post(2),
                AreaListingFixture.post(3)
            ],
            visibility: visibility,
            moderation: { ids in Self.decisions(removal, for: "other-address-3", among: ids) }
        )

        let listing = try await fixture.service.listing(.sample("other-address-1"))
        #expect(listing.state == .live)
        #expect(listing.owner == Samples.stranger)
        #expect(listing.revision == "other-post-1")
        #expect(listing.postedDate == Samples.now.addingTimeInterval(-60))
        #expect(listing.warning == ContentWarning(source: .operator))
        let removed = try await fixture.service.listing(.sample("other-address-3"))
        #expect(removed.state == .removed)
        #expect(removed.moderation == removal)
        await #expect(throws: ListingsError.notFound) {
            try await fixture.service.listing(.sample("other-address-2"))
        }
        await #expect(throws: ListingsError.notFound) { try await fixture.service.listing(.sample("nowhere")) }
    }

    @Test("The person's own listing shows to them, read by its address too, with its decision, though searches hide it")
    func ownListingsShowWhatVisibilityHides() async throws {
        let removal = ListingModeration(decision: ModerationDecision(outcome: .removed, decisionDate: Samples.now))
        let visibility = try await VisibilityFixture.visibility(denying: ["other-address-1"])
        let fixture = AreaListingFixture(
            posts: [AreaListingFixture.post(1, by: Samples.seller)],
            visibility: visibility,
            moderation: { ids in Self.decisions(removal, for: "other-address-1", among: ids) }
        )

        let own = try await fixture.service.ownListings(page: nil)
        let found = try await fixture.service.search(ListingQuery(sort: .newest), page: nil)
        let read = try await fixture.service.listing(.sample("other-address-1"))

        #expect(own.listings.map(\.id.rawValue) == ["other-address-1"])
        #expect(found.listings.isEmpty)
        #expect(read.owner == Samples.seller)
        #expect(read.state == .removed)
        #expect(read.moderation == removal)
        #expect(read.warning == nil)
    }

    @Test("The person's own listings are those the area serves, and those the journal keeps that it doesn't")
    func ownListingsMergeJournal() async throws {
        let removal = ListingModeration(decision: ModerationDecision(outcome: .removed, decisionDate: Samples.now))
        var elsewhere = AreaListingFixture.post(1, by: Samples.seller)
        elsewhere.expirationDate = Samples.day(60)
        let fixture = AreaListingFixture(
            posts: [elsewhere, AreaListingFixture.post(2)],
            moderation: { ids in Self.decisions(removal, for: "other-address-1", among: ids) }
        )
        let service = fixture.service
        let content = AreaListingFixture.content()
        let bicycles = AreaListingFixture.bicycles.id
        let expiring = try await service.create(in: bicycles, content, key: .sample("write-1"))
        fixture.clock.advance(by: .seconds(25 * 86_400))
        let live = try await service.create(in: bicycles, content, key: .sample("write-2"))
        let paused = try await service.create(in: bicycles, content, key: .sample("write-3"))
        _ = try await service.apply(.pause, to: paused.id, closing: nil, key: .sample("write-4"))
        let withdrawn = try await service.create(in: bicycles, content, key: .sample("write-5"))
        _ = try await service.apply(.close, to: withdrawn.id, closing: nil, key: .sample("write-6"))
        await fixture.area.setHoldsForReview(true)
        let held = try await service.create(in: bicycles, content, key: .sample("write-7"))
        fixture.clock.advance(by: .seconds(6 * 86_400))

        let own = try await service.ownListings(page: nil)

        let states = Dictionary(uniqueKeysWithValues: own.listings.map { ($0.id, $0.state) })
        #expect(states == [
            .sample("other-address-1"): .removed,
            live.id: .live,
            paused.id: .paused,
            withdrawn.id: .closed,
            held.id: .inReview,
            expiring.id: .expired
        ])
        #expect(own.nextPage == nil)
        let read = try #require(await Self.pageReads(of: fixture.area).first)
        #expect(read.cover == .everywhere)
        #expect(read.query.authors == [Samples.seller])
    }

    @Test("A listing that expired is still the person's on the device that posted it, after a relaunch too")
    func expiredStillOwnedOnThisDevice() async throws {
        let fixture = AreaListingFixture()
        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        fixture.clock.advance(by: .seconds(31 * 86_400))

        let own = try await fixture.service.ownListings(page: nil)
        let relaunched = try await fixture.relaunched().ownListings(page: nil)

        #expect(own.listings.map(\.id) == [listing.id])
        #expect(own.listings.map(\.state) == [.expired])
        #expect(relaunched.listings == own.listings)
        #expect(await fixture.area.posts.isEmpty)
    }

    @Test("A sold listing is still the person's, with who bought it, once its post expires, after a relaunch too")
    func soldStillOwnedAfterItsExpiry() async throws {
        let fixture = AreaListingFixture()
        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        fixture.clock.advance(by: .seconds(2 * 86_400))
        let deal = Listing.Closing(outcome: .completed, counterparty: Samples.buyer, closedDate: Samples.day(2))
        _ = try await fixture.service.apply(.close, to: listing.id, closing: deal, key: .sample("write-2"))
        fixture.clock.advance(by: .seconds(8 * 86_400))

        let own = try await fixture.service.ownListings(page: nil)
        let relaunched = try await fixture.relaunched().ownListings(page: nil)

        #expect(await fixture.area.posts.isEmpty)
        #expect(own.listings.map(\.id) == [listing.id])
        #expect(own.listings.map(\.state) == [.closed])
        #expect(own.listings.map(\.closing) == [deal])
        #expect(relaunched.listings == own.listings)
    }

    @Test("A listing held for review that the area serves later is listed once, as the area serves it")
    func reviewedListingListedOnce() async throws {
        let fixture = AreaListingFixture()
        await fixture.area.setHoldsForReview(true)
        let held = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        let draft = try #require(await AreaListingServiceWriteTests.publications(of: fixture.area).first?.draft)
        await fixture.area.receive(AreaPost(
            id: .sample("approved-1"),
            author: Samples.seller,
            address: .sample(held.id.rawValue),
            scope: draft.scope,
            creationDate: Samples.now,
            expirationDate: draft.expirationDate,
            body: draft.body
        ))

        let own = try await fixture.service.ownListings(page: nil)

        #expect(own.listings.map(\.id) == [held.id])
        #expect(own.listings.map(\.state) == [.live])
    }
}
