import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitModeration
import Testing

/// A check, as the app's background refresh runs it, looks for new listings that match each saved search whose alerts
/// are due, and yields an alert for each search that has some: listings posted since the search was saved or last
/// looked at, never the person's own, and never one it alerted before, across relaunches.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterAlertTests {
    /// A search for bicycles whose alerts are `alerts`, saved at ``Samples/now``.
    static func search(_ alerts: SavedSearch.Alerts = .asTheyCome) -> SavedSearch {
        SavedSearch(
            id: .sample("search-1"),
            name: "Bicycles",
            query: ListingQuery(categoryID: Samples.bicycles),
            alerts: alerts,
            creationDate: Samples.now
        )
    }

    /// A bicycle `id` of `owner`'s waiting for the moderators, so it goes live, posted at the clock's date, once
    /// they approve it.
    static func pending(_ id: String, owner: PersonID = Samples.stranger) -> Listing {
        var listing = Samples.bicycle(state: .inReview)
        listing.id = .sample(id)
        listing.owner = owner
        listing.postedDate = nil
        return listing
    }

    /// A fixture for ``Samples/buyer``, who saved `search`, over a service holding `listings` and ``Samples/bicycle``,
    /// someone else's bicycle posted before the search was saved.
    static func fixture(_ listings: [Listing], search: SavedSearch = search()) -> CenterFixture {
        CenterFixture(account: Samples.buyer, listings: [Samples.bicycle()] + listings, savedSearches: [search])
    }

    /// Has the moderators approve the listing `id` at the clock's date, which posts it then.
    static func approve(_ id: String, in fixture: CenterFixture) async throws {
        let decision = ModerationDecision(outcome: .approved, decisionDate: fixture.clock.date)
        try await fixture.service.decide(ListingModeration(decision: decision), for: .sample(id))
    }

    /// The alerts one check yields, read to its end.
    static func check(_ center: ListingCenter) async -> [SavedSearchAlert] {
        var alerts: [SavedSearchAlert] = []
        for await alert in await center.checkSavedSearches() {
            alerts.append(alert)
        }
        return alerts
    }

    /// The identifiers of the listings in `alerts`, alert by alert.
    static func listingIDs(_ alerts: [SavedSearchAlert]) -> [[Listing.ID]] {
        alerts.map { $0.listings.map(\.id) }
    }

    @Test("A check alerts the listings posted since the search was saved, once each, and never the person's own")
    func alertsNewListingsOnce() async throws {
        let fixture = Self.fixture([
            Self.pending("bike-2"), Self.pending("bike-3"), Self.pending("own-1", owner: Samples.buyer)
        ])
        try await fixture.start()
        #expect(await Self.check(fixture.center).isEmpty)

        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-2", in: fixture)
        try await Self.approve("own-1", in: fixture)
        let alerts = await Self.check(fixture.center)
        #expect(alerts.map(\.search) == [Self.search()])
        #expect(Self.listingIDs(alerts) == [[.sample("bike-2")]])

        fixture.clock.advance(by: .seconds(20 * 60))
        try await Self.approve("bike-3", in: fixture)
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-3")]])
        fixture.clock.advance(by: .seconds(20 * 60))
        #expect(await Self.check(fixture.center).isEmpty)
    }

    @Test("Listings that come within the quiet period wait for it to end, then alert together, newest first")
    func quietPeriod() async throws {
        let fixture = Self.fixture([Self.pending("bike-2"), Self.pending("bike-3"), Self.pending("bike-4")])
        try await fixture.start()
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-2", in: fixture)
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-2")]])

        fixture.clock.advance(by: .seconds(5 * 60))
        try await Self.approve("bike-3", in: fixture)
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-4", in: fixture)
        let searches = await fixture.service.requests.count { $0.kind == .search }
        #expect(await Self.check(fixture.center).isEmpty)
        #expect(await fixture.service.requests.count { $0.kind == .search } == searches)

        fixture.clock.advance(by: .seconds(9 * 60))
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-4"), .sample("bike-3")]])
    }

    @Test("A daily search alerts at most once a day")
    func daily() async throws {
        let fixture = Self.fixture([Self.pending("bike-2"), Self.pending("bike-3")], search: Self.search(.daily))
        try await fixture.start()
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-2", in: fixture)
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-2")]])

        fixture.clock.advance(by: .seconds(3_600))
        try await Self.approve("bike-3", in: fixture)
        fixture.clock.advance(by: .seconds(22 * 3_600))
        #expect(await Self.check(fixture.center).isEmpty)
        fixture.clock.advance(by: .seconds(3_600))
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-3")]])
    }

    @Test("Once the person looks at a search's results, only listings posted after the look alert")
    func lookedAt() async throws {
        let fixture = Self.fixture([Self.pending("bike-2"), Self.pending("bike-3")])
        try await fixture.start()
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-2", in: fixture)
        fixture.clock.advance(by: .seconds(60))
        let viewed = try await fixture.center.markViewed(Self.search().id)
        #expect(await fixture.center.outcome(of: viewed) == .applied)

        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-3", in: fixture)
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-3")]])
    }

    @Test("A search with alerts off isn't searched")
    func alertsOff() async throws {
        let fixture = Self.fixture([Self.pending("bike-2")], search: Self.search(.off))
        try await fixture.start()
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-2", in: fixture)
        #expect(await Self.check(fixture.center).isEmpty)
        #expect(await fixture.service.requests.contains { $0.kind == .search } == false)
    }

    @Test("A search the backend couldn't run stays due, and the next check alerts what it missed")
    func failedSearchStaysDue() async throws {
        let fixture = Self.fixture([Self.pending("bike-2")])
        try await fixture.start()
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-2", in: fixture)
        await fixture.service.setError(.serverUnavailable, for: .search)
        #expect(await Self.check(fixture.center).isEmpty)

        await fixture.service.setError(nil, for: .search)
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-2")]])
    }

    @Test("What alerted, and when, carries over a relaunch")
    func keptAcrossRelaunch() async throws {
        let fixture = Self.fixture([Self.pending("bike-2"), Self.pending("bike-3")])
        try await fixture.start()
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-2", in: fixture)
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-2")]])
        await fixture.center.stop()

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-3", in: fixture)
        #expect(await Self.check(relaunched).isEmpty)
        fixture.clock.advance(by: .seconds(15 * 60))
        #expect(Self.listingIDs(await Self.check(relaunched)) == [[.sample("bike-3")]])
    }

    @Test("A data wipe erases what alerted")
    func wipeErasesRecords() async throws {
        let fixture = Self.fixture([Self.pending("bike-2")])
        try await fixture.start()
        fixture.clock.advance(by: .seconds(60))
        try await Self.approve("bike-2", in: fixture)
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-2")]])

        try await fixture.center.removeAll()
        #expect(try fixture.store.load("listings/cache/saved-search-alerts") == nil)
        await fixture.center.refresh([.savedSearches])
        #expect(Self.listingIDs(await Self.check(fixture.center)) == [[.sample("bike-2")]])
    }
}
