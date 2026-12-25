import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitPlaces
import Testing

// MARK: - Listings as area posts

extension LogCoverageTests {
    @Test("A marketplace of area posts logs counts, moves, states and codes, never what a listing says or where")
    func areaListings() async throws {
        let sync = SavedListingsInMemory { Samples.now }
        let fixture = AreaListingFixture(savedListings: sync, log: log)
        let service = fixture.service
        let created = try await service.create(in: Samples.bicycles, Personal.content, key: .sample("write-1"))
        let query = ListingQuery(text: Personal.queryText, area: .region(Personal.regionCode))
        _ = try await service.search(query, page: nil)
        var edited = Personal.content
        edited.details = Personal.reportDetails
        fixture.clock.advance(by: .seconds(60))
        _ = try await service.update(
            created.id,
            in: Samples.bicycles,
            to: edited,
            baseRevision: created.revision,
            key: .sample("write-2")
        )
        fixture.clock.advance(by: .seconds(60))
        _ = try await service.apply(.pause, to: created.id, closing: nil, key: .sample("write-3"))
        fixture.clock.advance(by: .seconds(40 * 86_400))
        _ = try await service.apply(.resume, to: created.id, closing: nil, key: .sample("write-4"))
        _ = try await service.ownListings(page: nil)
        try await service.delete(created.id, key: .sample("write-5"))
        await fixture.area.setError(.rateLimited(retryAfter: .seconds(30)), for: .page)
        await #expect(throws: ListingsError.self) { try await service.search(query, page: nil) }

        try await service.setSaved(true, for: created.id, key: .sample("write-6"))
        _ = try await service.savedListings()
        await sync.setError(.limitReached)
        await #expect(throws: ListingsError.limitReached) { try await service.savedListings() }
        var registry = Registry()
        service.register(into: &registry)
        try await service.removeAll()

        let category = "listings.area"
        let id = token(created.id)
        expectEntry(.info, category, "Posted the listing \(id), live")
        expectEntry(.debug, category, "Searched 1 posts: 0 matches, 0 hidden, none left")
        expectEntry(.info, category, "Edited the listing \(id), live")
        expectEntry(.info, category, "Made the move pause on \(id): paused")
        expectEntry(.info, category, "Didn't resume the listing \(id), which expired while it was paused")
        expectEntry(.debug, category, "Read 1 own listings, 1 of them from the journal")
        expectEntry(.info, category, "Deleted the listing \(id)")
        expectEntry(.warning, category, "The area couldn't read a page: ListingsError.rateLimited(retryAfter: ")
        expectEntry(.info, category, "Made the save of \(id)")
        expectEntry(.debug, category, "Read 1 saved listings")
        expectEntry(.warning, category, "Couldn't read the saved listings: ListingsError.limitReached")
        expectEntry(.debug, category, "Added the step that removes the journal to the registry")
        expectEntry(.notice, category, "Removed the journal")
        expectNothingPersonal()
    }

    @Test("Listings the person may not see are logged by their count and a redacted identifier, never why")
    func areaVisibility() async throws {
        let blockedSeller = PersonID.sample("seller-2")
        let visibility = try await VisibilityFixture.visibility(blocking: [.person(blockedSeller)])
        let fixture = AreaListingFixture(
            posts: [AreaListingFixture.post(1), AreaListingFixture.post(2, by: blockedSeller)],
            visibility: visibility,
            log: log
        )
        let hidden = Listing.ID.sample("other-address-2")

        _ = try await fixture.service.search(ListingQuery(sort: .newest), page: nil)
        await #expect(throws: ListingsError.notFound) { try await fixture.service.listing(hidden) }

        let category = "listings.area"
        expectEntry(.debug, category, "Searched 2 posts: 1 matches, 1 hidden, none left")
        expectEntry(.debug, category, "Left out the listing \(token(hidden)): the person may not see it")
        expectNothingPersonal()
    }

    @Test("A withdrawal the copies of a post are still to take logs that it waits, never what the listing says")
    func areaWithdrawalPendingAtTheCopies() async throws {
        let fixture = AreaListingFixture(log: log)
        let created = try await fixture.service.create(in: Samples.bicycles, Personal.content, key: .sample("write-1"))
        await fixture.area.setError(.copiesPending, for: .withdraw)
        await #expect(throws: ListingsError.serverUnavailable) {
            try await fixture.service.apply(.pause, to: created.id, closing: nil, key: .sample("write-2"))
        }
        await fixture.area.setError(nil, for: .withdraw)
        _ = try await fixture.service.apply(.pause, to: created.id, closing: nil, key: .sample("write-2"))

        let category = "listings.area"
        let id = token(created.id)
        expectEntry(
            .notice, category, "The area withdrew the listing \(id); copies elsewhere may take the withdrawal later"
        )
        expectEntry(.info, category, "Every copy of the listing \(id) has the withdrawal of an earlier move")
        expectNothingPersonal()
    }
}
