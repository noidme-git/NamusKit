import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitModeration
import NamusKitPlaces
import Testing

/// The public names 0.1.0 had that this version replaced, kept for one minor as deprecated forwarders: a listing's
/// moderation under the kit's own decision's names, the area service's hiding closure, and the listing report path,
/// which now reports nothing, since a listing is reported through NamusKitModeration's report desk. Delete this suite
/// with the forwarders.
@Suite(.timeLimit(.minutes(1)))
struct DeprecatedNamesTests {
    @available(*, deprecated, message: "It checks the moderation names kept for one minor as forwarders")
    @Test("The kit's own decision's names make and change a listing's moderation through NamusKitModeration's decision")
    func moderationNamesForward() {
        var moderation = ListingModeration(
            outcome: .recategorized,
            reasons: [.init(id: "wrong-category", title: "Listed in the wrong category", details: "Moved.")],
            fields: [.category],
            decisionDate: Samples.day(-2),
            isAutomated: true,
            appeal: .init(endDate: Samples.day(5), state: .open),
            previousCategoryID: .sample("sports")
        )
        #expect(moderation == ListingModerationTests.amended)
        #expect(moderation.outcome == .amended)
        #expect(moderation.reasons.map(\.id) == ["wrong-category"])
        #expect(moderation.decisionDate == Samples.day(-2))
        #expect(moderation.isAutomated)
        #expect(moderation.appeal?.endDate == Samples.day(5))

        moderation.outcome = .removed
        moderation.reasons = []
        moderation.decisionDate = Samples.now
        moderation.isAutomated = false
        moderation.appeal?.endDate = nil
        #expect(moderation.decision == ModerationDecision(
            outcome: .removed, decisionDate: Samples.now, appeal: .init(deadlineDate: nil, state: .open)
        ))
        moderation.appeal = nil
        #expect(moderation.decision.appeal == nil)
    }

    @available(*, deprecated, message: "It checks decide(_:for:) with a decision alone, kept for one minor")
    @Test("Deciding with a decision alone keeps it as the listing's moderation, with no field and no earlier category")
    func decideWithADecision() async throws {
        let service = InMemoryListingServiceTests.service(listings: [Samples.bicycle()])
        let removal = ModerationDecision(outcome: .removed, decisionDate: Samples.now)

        try await service.decide(removal, for: Samples.bicycle().id)

        let listing = try await service.listing(Samples.bicycle().id)
        #expect(listing.moderation == ListingModeration(decision: removal))
        #expect(listing.state == .removed)
    }

    @available(*, deprecated, message: "It checks the hiding closure kept for one minor as a forwarder")
    @Test("An area service given a hiding closure still keeps the listings it names out of searches and reads")
    func hidingClosureForwards() async throws {
        let area = InMemoryAreaPostService(
            author: Samples.seller,
            posts: [AreaListingFixture.post(1), AreaListingFixture.post(2, title: "Hidden bicycle")],
            pageSize: 100
        ) { Samples.now }
        let service = AreaListingService(
            owner: Samples.seller,
            area: area,
            categories: AreaListingFixture.tree,
            indexing: AreaListingFixture.indexing,
            store: InMemoryFileStore(),
            hiding: { $0.content.title.hasPrefix("Hidden") },
            now: { Samples.now }
        )

        let results = try await service.search(ListingQuery(sort: .newest), page: nil)

        #expect(results.listings.map(\.id.rawValue) == ["other-address-1"])
        await #expect(throws: ListingsError.notFound) { try await service.listing(.sample("other-address-2")) }
    }

    @available(*, deprecated, message: "It checks the report path kept for one minor, which reports nothing")
    @Test("The centre's and the service's report queue nothing, send nothing, and throw unsupported")
    func reportPathReportsNothing() async throws {
        let sink = InMemoryLogSink()
        let fixture = CenterFixture(
            listings: [Samples.bicycle()], log: Log(category: "app", sink: sink, minimumLevel: .debug)
        )
        try await fixture.start()
        let report = ListingReport(listingID: Samples.bicycle().id, reasonID: "scam", details: Personal.reportDetails)

        await #expect(throws: ListingsError.unsupported) { try await fixture.center.report(report) }
        await #expect(throws: ListingsError.unsupported) {
            try await fixture.service.report(report, key: ListingWrite.ID())
        }

        #expect(await fixture.center.snapshot.writes.isEmpty)
        #expect(await fixture.service.requests.allSatisfy { $0.key == nil })
        #expect(sink.entries.contains { $0.level == .notice && $0.message.hasPrefix("Asked to report a listing") })
        #expect(sink.entries.allSatisfy { !$0.message.contains(Personal.reportDetails) })
    }
}
