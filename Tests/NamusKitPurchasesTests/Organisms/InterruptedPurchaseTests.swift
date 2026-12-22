import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// Purchases that don't end where they began: a second tap while one is under way, a purchase the App Store
/// interrupts to ask the person something first, Ask to Buy, and an app that ends before a purchase is delivered.
@Suite("Interrupted purchases")
struct InterruptedPurchaseTests {
    let clock = ManualClock(startDate: Sample.start)
    let recorder = EventRecorder()

    func makeCenter(_ marketplace: some Marketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: recorder.closure)
    }

    @Test(.timeLimit(.minutes(1)))
    func aSecondPurchaseOfTheSameProductWhileOneIsUnderWayIsTurnedDown() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.hold(.purchase)
        let center = makeCenter(marketplace)
        let first = Task { await center.purchase(Sample.coins) }
        #expect(await eventually { await marketplace.heldCallCount(of: .purchase) == 1 })

        #expect(await center.purchase(Sample.coins) == .failed(.purchaseInProgress))
        guard case .purchased = await center.purchase(Sample.lifetime) else {
            Issue.record("Another product should be bought meanwhile")
            return
        }
        await marketplace.release(.purchase)

        guard case .purchased = await first.value else {
            Issue.record("The first purchase should go through")
            return
        }
        #expect(await marketplace.purchaseRequests.map(\.productID) == [Sample.coins.id, Sample.lifetime.id])
        guard case .purchased = await center.purchase(Sample.coins) else {
            Issue.record("The product should be bought again once the first purchase ended")
            return
        }
    }

    @Test func aPurchaseTheAppStoreInterruptsArrivesLaterThroughTheUpdates() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.setPurchaseBehavior(.cancel)
        let center = makeCenter(marketplace)
        await center.start()

        #expect(await center.purchase(Sample.lifetime) == .cancelled)
        await marketplace.send(.verified(Sample.purchase(3)))

        #expect(await eventually { await marketplace.finishedPurchaseIDs == [3] })
        #expect(await center.entitlements.contains(Sample.lifetime.id))
        #expect(recorder.deliveredIDs == [3])
    }

    @Test func aPurchaseLeftUndeliveredWhenTheAppEndedIsDeliveredAtTheNextLaunch() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let failing = EventRecorder()
        failing.setFailing(true)
        let firstLaunch = PurchaseCenter(
            marketplace: marketplace,
            clock: clock,
            now: { clock.date },
            handle: failing.closure
        )
        guard case .purchased(let bought) = await firstLaunch.purchase(Sample.coins) else {
            Issue.record("The purchase should go through")
            return
        }
        #expect(await marketplace.unfinishedPurchases() == [.verified(bought)])

        let nextLaunch = makeCenter(marketplace)
        await nextLaunch.start()

        #expect(recorder.deliveredIDs == [bought.id])
        #expect(await marketplace.finishedPurchaseIDs == [bought.id])
    }

    @Test func anAskToBuyRequestApprovedWhileTheAppWasClosedIsDeliveredAtLaunch() async {
        let approved = Sample.purchase(6)
        let marketplace = InMemoryMarketplace(
            products: Sample.all,
            unfinished: [.verified(approved)],
            now: { clock.date }
        )
        let center = makeCenter(marketplace)

        await center.start()

        #expect(recorder.deliveredIDs == [6])
        #expect(await center.entitlements.contains(Sample.lifetime.id))
    }

    @Test func aDeclinedAskToBuyRequestLeavesNothingBehind() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.setPurchaseBehavior(.pending)
        let center = makeCenter(marketplace)
        await center.start()

        #expect(await center.purchase(Sample.lifetime) == .pending)
        await center.refreshEntitlements()

        #expect(await center.entitlements.isEmpty)
        #expect(recorder.events.isEmpty)
        #expect(await marketplace.unfinishedPurchases().isEmpty)
    }
}
