import Foundation
import Testing
@testable import NamusKitPurchases

/// Moving between subscriptions in one group. An upgrade starts at once and replaces the lower subscription; a
/// downgrade, or a crossgrade to a different period, starts at the next renewal, and until then the App Store answers
/// the purchase with the current subscription's own transaction.
@Suite("Changing plans in a subscription group")
struct PlanChangeTests {
    let clock = ManualClock(Sample.start)
    let recorder = EventRecorder()
    let periodEnd = Sample.start + 30 * 86_400

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: clock.closure, handle: recorder.closure)
    }

    @Test func aDowngradeWaitsForTheRenewalAndChargesNothingNow() async {
        let yearly = Sample.purchase(1, of: Sample.yearly, expiresAt: periodEnd)
        let marketplace = InMemoryMarketplace(
            products: Sample.all,
            entitlements: [.verified(yearly)],
            now: clock.closure
        )
        await marketplace.setPurchaseBehavior(.changeAtRenewal)
        let center = makeCenter(marketplace)
        await center.start()

        let outcome = await center.purchase(Sample.monthly)

        #expect(outcome == .scheduled(yearly))
        #expect(await marketplace.purchaseRequests == [.init(productID: Sample.monthly.id)])
        #expect(await center.entitlements.productIDs == [Sample.yearly.id])
        #expect(recorder.events.isEmpty)
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
    }

    @Test func theNewPlanArrivesAsAPurchaseWhenTheSubscriptionRenews() async {
        let yearly = Sample.purchase(1, of: Sample.yearly, expiresAt: periodEnd)
        let marketplace = InMemoryMarketplace(
            products: Sample.all,
            entitlements: [.verified(yearly)],
            now: clock.closure
        )
        await marketplace.setPurchaseBehavior(.changeAtRenewal)
        let center = makeCenter(marketplace)
        await center.start()
        _ = await center.purchase(Sample.monthly)

        clock.advance(by: periodEnd.timeIntervalSince(Sample.start))
        let renewal = Sample.purchase(
            2,
            of: Sample.monthly,
            purchasedAt: periodEnd,
            expiresAt: periodEnd + 30 * 86_400
        )
        await marketplace.send(.verified(renewal))

        #expect(await eventually { await center.entitlements.productIDs == [Sample.monthly.id] })
        #expect(recorder.deliveredIDs == [2])
    }

    @Test func withoutASubscriptionInTheGroupTheChangeIsAPurchase() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        await marketplace.setPurchaseBehavior(.changeAtRenewal)
        let center = makeCenter(marketplace)

        let outcome = await center.purchase(Sample.monthly)

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.productID == Sample.monthly.id)
        #expect(recorder.deliveredIDs == [purchase.id])
    }

    @Test func anUpgradeBoughtInTheAppStartsAtOnce() async {
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: periodEnd)
        let marketplace = InMemoryMarketplace(
            products: Sample.all,
            entitlements: [.verified(monthly)],
            now: clock.closure
        )
        let center = makeCenter(marketplace)
        await center.start()

        let outcome = await center.purchase(Sample.yearly)
        let upgraded = Sample.purchase(1, of: Sample.monthly, expiresAt: periodEnd, isUpgraded: true)
        await marketplace.send(.verified(upgraded))

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.productID == Sample.yearly.id)
        #expect(await eventually { await center.entitlements.productIDs == [Sample.yearly.id] })
        #expect(recorder.deliveredIDs == [purchase.id])
    }
}
