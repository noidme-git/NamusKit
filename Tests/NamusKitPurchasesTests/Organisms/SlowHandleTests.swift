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

    /// A center whose `handle` waits at the gate for purchase 4 alone, then records each event in `recorder`.
    func makeCenter(_ marketplace: InMemoryMarketplace, recordingIn recorder: EventRecorder) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: { [gate] event in
            if case .purchased(let purchase) = event, purchase.id == 4 {
                await gate.pass()
            }
            try await recorder.closure(event)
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

    /// Purchases that arrive go to `handle` one after another, in the order they came, but each is read into the
    /// entitlements as it arrives: only the first waits at the gate, so one handled out of turn would be recorded
    /// first.
    @Test func aPurchaseArrivingWhileAnotherIsHandledEntitlesWithoutWaitingForIt() async {
        let recorder = EventRecorder()
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace, recordingIn: recorder)
        await center.start()
        await marketplace.send(.verified(Sample.purchase(4)))
        #expect(await eventually { await gate.waiterCount == 1 })

        await marketplace.send(.verified(Sample.purchase(5, of: Sample.monthly, expiresAt: Sample.start + 30 * 86_400)))
        #expect(await eventually { await center.entitlements.contains(Sample.monthly.id) })

        await gate.open()
        #expect(await eventually { await marketplace.finishedPurchaseIDs == [4, 5] })
        #expect(recorder.deliveredIDs == [4, 5])
    }

    /// A purchase that arrived and waits its turn when the center stops stays unfinished, and is handled at the next
    /// start or restore, like any purchase left unfinished.
    @Test func aPurchaseWaitingItsTurnWhenTheCenterStopsIsHandledAtTheNextRestore() async throws {
        let recorder = EventRecorder()
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace, recordingIn: recorder)
        await center.start()
        await marketplace.send(.verified(Sample.purchase(4)))
        #expect(await eventually { await gate.waiterCount == 1 })
        await marketplace.send(.verified(Sample.purchase(5, of: Sample.monthly, expiresAt: Sample.start + 30 * 86_400)))
        #expect(await eventually { await center.entitlements.contains(Sample.monthly.id) })

        await center.stop()
        await gate.open()
        #expect(await eventually { await marketplace.finishedPurchaseIDs == [4] })
        #expect(await marketplace.unfinishedPurchases().map(\.unsafeValue.id) == [5])

        try await center.restore()
        #expect(recorder.deliveredIDs == [4, 5])
        #expect(await marketplace.finishedPurchaseIDs == [4, 5])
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
