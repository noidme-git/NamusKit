import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// The marketplace counts a purchase among the entitlements whether or not it's finished, so the entitlements never
/// wait for `handle`, the app's own code, which may be slow: each test holds `handle` at a gate and reads them.
@Suite("A slow handle", .timeLimit(.minutes(1)))
struct SlowHandleTests {
    let clock = ManualClock(startDate: Sample.start)
    let gate = Gate()

    /// A center whose `handle` waits at the gate.
    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: { [gate] _ in
            await gate.pass()
        })
    }

    @Test func startReadsTheEntitlementsWithoutWaitingForHandle() async {
        let subscription = Sample.purchase(4, of: Sample.monthly, expiresAt: Sample.start + 30 * 86_400)
        let marketplace = InMemoryMarketplace(unfinished: [.verified(subscription)], now: { clock.date })
        let center = makeCenter(marketplace)

        let starting = Task { await center.start() }
        #expect(await eventually { await gate.waiterCount == 1 })

        #expect(await center.entitlements.contains(Sample.monthly.id))
        await gate.open()
        await starting.value
        #expect(await marketplace.finishedPurchaseIDs == [4])
    }

    @Test func anArrivingPurchaseEntitlesWithoutWaitingForHandle() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(4)))
        #expect(await eventually { await gate.waiterCount == 1 })

        #expect(await center.entitlements.contains(Sample.lifetime.id))
        await gate.open()
        #expect(await eventually { await marketplace.finishedPurchaseIDs == [4] })
    }

    @Test func aRestoreReadsTheEntitlementsWithoutWaitingForHandle() async throws {
        let marketplace = InMemoryMarketplace(unfinished: [.verified(Sample.purchase(4))], now: { clock.date })
        let center = makeCenter(marketplace)

        let restoring = Task { try await center.restore() }
        #expect(await eventually { await gate.waiterCount == 1 })

        #expect(await center.entitlements.contains(Sample.lifetime.id))
        await gate.open()
        try await restoring.value
        #expect(await marketplace.finishedPurchaseIDs == [4])
    }
}
