import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// A refresh never writes over a change that landed while it read: a part that changed meanwhile is read again, once,
/// and keeps the copy held when it changes again.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterRefreshTests {
    @Test("A listing made while the person's listings are read stays: they're read again, and kept with it")
    func createDuringRefresh() async throws {
        let fixture = CenterFixture(readsLate: true)
        try await fixture.start()
        let draft = try await fixture.draft()
        await fixture.late.delayReads()
        let center = fixture.center
        async let refreshed = center.refresh([.ownListings])
        #expect(await eventually { await fixture.late.waitingCount == 1 })

        let write = try await center.submit(draft.id)
        #expect(await center.outcome(of: write) == .applied)
        await fixture.late.deliver()
        #expect(await refreshed.isEmpty)

        let listing = try #require(await fixture.service.listings.first)
        #expect(await center.snapshot.ownListings.map(\.id) == [listing.id])
        #expect(await center.snapshot.drafts.isEmpty)
        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.snapshot.ownListings.map(\.id) == [listing.id])
    }

    @Test("A part that changes again while it's read again keeps the copy held, not dated as refreshed")
    func changedTwiceDuringRefresh() async throws {
        let fixture = CenterFixture(readsLate: true)
        try await fixture.start()
        let first = try await fixture.draft()
        let second = try await fixture.draft()
        fixture.clock.advance(by: .seconds(60))
        await fixture.late.delayReads(2)
        let center = fixture.center
        async let refreshed = center.refresh([.ownListings])
        #expect(await eventually { await fixture.late.waitingCount == 1 })
        let firstWrite = try await center.submit(first.id)
        #expect(await center.outcome(of: firstWrite) == .applied)
        await fixture.late.deliver()
        #expect(await eventually { await fixture.late.waitingCount == 1 })
        let secondWrite = try await center.submit(second.id)
        #expect(await center.outcome(of: secondWrite) == .applied)
        await fixture.late.deliver()
        #expect(await refreshed.isEmpty)

        let snapshot = await center.snapshot
        #expect(snapshot.ownListings.count == 2)
        #expect(snapshot.refreshDates[.ownListings] == Samples.now)
        #expect(await fixture.service.requests.count { $0.kind == .ownListings } == 3)
    }
}
