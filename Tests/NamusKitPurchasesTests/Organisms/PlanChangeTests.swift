import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// Moving between subscriptions in one group. An upgrade starts at once and replaces the lower subscription; a
/// downgrade, or a crossgrade to a different period, starts at the next renewal, and until then the App Store answers
/// the purchase with the current subscription's own transaction.
@Suite("Changing plans in a subscription group", .timeLimit(.minutes(1)))
struct PlanChangeTests {
    let clock = ManualClock(startDate: Sample.start)
    let recorder = EventRecorder()
    let periodEnd = Sample.start + 30 * 86_400

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: recorder.closure)
    }

    @Test func aDowngradeWaitsForTheRenewalAndChargesNothingNow() async {
        let yearly = Sample.purchase(1, of: Sample.yearly, expiresAt: periodEnd)
        let marketplace = InMemoryMarketplace(
            products: Sample.all,
            entitlements: [.verified(yearly)],
            now: { clock.date }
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
            now: { clock.date }
        )
        await marketplace.setPurchaseBehavior(.changeAtRenewal)
        let center = makeCenter(marketplace)
        await center.start()
        _ = await center.purchase(Sample.monthly)

        clock.advance(by: .seconds(periodEnd.timeIntervalSince(Sample.start)))
        let renewal = Sample.purchase(
            2,
            of: Sample.monthly,
            purchasedAt: periodEnd,
            expiresAt: periodEnd + 30 * 86_400
        )
        await marketplace.send(.verified(renewal))

        #expect(await eventually { await marketplace.finishedPurchaseIDs == [2] })
        #expect(await center.entitlements.productIDs == [Sample.monthly.id])
        #expect(recorder.deliveredIDs == [2])
    }

    @Test func withoutASubscriptionInTheGroupTheChangeIsAPurchase() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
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
            now: { clock.date }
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

    @Test func anAnswerFromAnotherGroupIsNeverTakenForAChangeAtRenewal() async {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let elsewhere = MarketplaceProduct(
            id: "other.monthly",
            kind: .autoRenewableSubscription,
            displayName: "Other monthly",
            displayPrice: "$1.99",
            price: 1.99,
            currencyCode: "USD",
            subscription: SubscriptionTerms(groupID: "other", period: BillingPeriod(1, .month))
        )
        let odd = Sample.purchase(5, of: elsewhere, expiresAt: periodEnd)
        let base = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let marketplace = WrappedMarketplace(base, purchaseAnswer: .completed(.verified(odd)))
        let center = PurchaseCenter(
            marketplace: marketplace,
            log: log,
            clock: clock,
            now: { clock.date },
            handle: recorder.closure
        )

        let outcome = await center.purchase(Sample.monthly)

        #expect(outcome == .purchased(odd))
        #expect(recorder.deliveredIDs == [odd.id])
        #expect(await base.finishedPurchaseIDs == [odd.id])
        #expect(sink.entries.contains { entry in
            entry.level == .warning && entry.message.hasSuffix("handled as it is")
        })
        #expect(sink.entries.allSatisfy { entry in
            !entry.message.contains("other.monthly") && !entry.message.contains("pro.monthly")
        })
    }
}
