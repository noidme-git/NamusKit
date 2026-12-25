import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// The app's centre over the service: a delete the app's relay took while a mirror may take it only later waits for
/// that change alone, so a change to another listing goes at once.
extension DeletionTests {
    @Test func aDeleteAMirrorMayTakeLaterWaitsAloneWhileAChangeToAnotherListingGoes() async throws {
        let service = market.service()
        let first = try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-1")).id
        let second = try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-2")).id
        let clock = market.clock
        let center = ListingCenter(
            service: service, account: service.owner, store: market.store, clock: clock, now: { clock.date }
        )
        try await center.start()
        #expect(await center.refresh([.ownListings]).isEmpty)
        await market.mirror.setPolicy { event in
            event.kind == .deletion ? RelayReason("rate-limited: slow down") : nil
        }

        _ = try await center.delete(first)
        #expect(await eventually { await center.snapshot.write(for: .listing(first))?.state == .waiting })
        let sale = Listing.Closing(outcome: .completed, closedDate: clock.date)
        let sold = try await center.apply(.close, to: second, closing: sale)

        #expect(await center.outcome(of: sold) == .applied)
        let state = await center.snapshot.write(for: .listing(first))?.state
        #expect(state == .waiting || state == .sending, "The delete still waits for the mirror")
        #expect(await market.app.storedEvents.compactMap(\.address?.tagValue) == [second.rawValue])
        await center.stop()
    }
}
