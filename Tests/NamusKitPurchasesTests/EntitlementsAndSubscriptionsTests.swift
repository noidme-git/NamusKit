import Foundation
import Testing
@testable import NamusKitPurchases

@Suite("Entitlements over time")
struct EntitlementUpdatesTests {
    let clock = ManualClock(Sample.start)

    @Test func aSubscriptionLeavesTheEntitlementsWhenItExpires() async {
        let expiry = Sample.start.addingTimeInterval(3_600)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: expiry)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: clock.closure)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)
        await center.start()
        #expect(await center.entitlements.contains(Sample.monthly.id))

        clock.advance(by: 3_599)
        #expect(await center.entitlements.contains(Sample.monthly.id))

        clock.advance(by: 1)
        #expect(await center.entitlements.isEmpty)
    }

    @Test func refreshingLeavesOutWhatDoesntGrantAccess() async {
        let entitlements: [Verification<Purchase>] = [
            .verified(Sample.purchase(1)),
            .unverified(Sample.purchase(2, of: Sample.monthly, expiresAt: Sample.start + 86_400)),
            .verified(Sample.purchase(3, of: Sample.yearly, expiresAt: Sample.start - 1))
        ]
        let marketplace = InMemoryMarketplace(entitlements: entitlements, now: clock.closure)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        await center.refreshEntitlements()

        #expect(await center.entitlements.productIDs == [Sample.lifetime.id])
    }

    @Test func updatesStartWithTheCurrentEntitlementsThenOnlyChanges() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)
        var updates = await center.entitlementUpdates().makeAsyncIterator()

        let first = await updates.next()
        #expect(first == Entitlements.empty)

        await center.refreshEntitlements()          // unchanged: nothing sent
        _ = await center.purchase(Sample.lifetime)  // changed

        let next = await updates.next()
        #expect(next?.productIDs == [Sample.lifetime.id])
    }

    @Test func everyReaderGetsTheChanges() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)
        var first = await center.entitlementUpdates().makeAsyncIterator()
        var second = await center.entitlementUpdates().makeAsyncIterator()
        _ = await first.next()
        _ = await second.next()

        _ = await center.purchase(Sample.lifetime)

        let firstChange = await first.next()
        let secondChange = await second.next()
        #expect(firstChange?.contains(Sample.lifetime.id) == true)
        #expect(secondChange?.contains(Sample.lifetime.id) == true)
    }

    @Test func aReaderThatFallsBehindGetsTheNewest() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)
        var updates = await center.entitlementUpdates().makeAsyncIterator()

        _ = await center.purchase(Sample.lifetime)
        _ = await center.purchase(Sample.monthly)

        let newest = await updates.next()
        #expect(newest?.productIDs == [Sample.lifetime.id, Sample.monthly.id])
    }
}

@Suite("Subscriptions, restore and refunds")
struct SubscriptionStatusTests {
    let clock = ManualClock(Sample.start)

    func subscription(_ state: GroupSubscription.State, id: UInt64, expiresIn days: Double,
                      ownership: Purchase.Ownership = .purchased) -> GroupSubscription {
        GroupSubscription(
            state: state,
            latestPurchase: Sample.purchase(
                id,
                of: Sample.monthly,
                expiresAt: Sample.start + days * 86_400,
                ownership: ownership
            ),
            renewal: GroupSubscription.Renewal(willAutoRenew: state == .subscribed)
        )
    }

    @Test func theSubscriptionWithTheMostAccessIsChosen() async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let own = subscription(.expired, id: 1, expiresIn: 90)
        let shared = subscription(.subscribed, id: 2, expiresIn: 10, ownership: .familyShared)
        await marketplace.setSubscriptions([.verified(own), .verified(shared)], inGroup: "pro")
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        let chosen = try await center.subscription(inGroup: "pro")

        #expect(chosen == shared)
        #expect(chosen?.isActive == true)
    }

    @Test func betweenEqualStatesTheOneThatEndsLaterIsChosen() async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let sooner = subscription(.inGracePeriod, id: 1, expiresIn: 5)
        let later = subscription(.inGracePeriod, id: 2, expiresIn: 6)
        await marketplace.setSubscriptions([.verified(sooner), .verified(later)], inGroup: "pro")
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        #expect(try await center.subscription(inGroup: "pro") == later)
    }

    @Test func anUnverifiedSubscriptionIsLeftOut() async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let tampered = subscription(.subscribed, id: 1, expiresIn: 300)
        let real = subscription(.inBillingRetry, id: 2, expiresIn: -1)
        await marketplace.setSubscriptions([.unverified(tampered), .verified(real)], inGroup: "pro")
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        let chosen = try await center.subscription(inGroup: "pro")

        #expect(chosen == real)
        #expect(chosen?.isActive == false)
    }

    @Test func aGroupWithoutSubscriptionsHasNone() async throws {
        let center = PurchaseCenter(marketplace: InMemoryMarketplace(now: clock.closure), now: clock.closure)

        #expect(try await center.subscription(inGroup: "pro") == nil)
    }

    @Test func aFailureToReadSubscriptionsIsThrown() async {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        await marketplace.setError(.networkUnavailable, for: .subscriptions)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        await #expect(throws: PurchaseError.networkUnavailable) {
            try await center.subscription(inGroup: "pro")
        }
    }

    @Test func restoreSyncsAndReadsTheEntitlements() async throws {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))], now: clock.closure)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        try await center.restore()

        #expect(await marketplace.syncCount == 1)
        #expect(await center.entitlements.contains(Sample.lifetime.id))
    }

    @Test func aCancelledRestoreThrowsAndChangesNothing() async {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))], now: clock.closure)
        await marketplace.setError(.cancelled, for: .sync)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        await #expect(throws: PurchaseError.cancelled) {
            try await center.restore()
        }
        #expect(await center.entitlements.isEmpty)
    }

    @Test(arguments: RefundRequestOutcome.allCases)
    func aRefundRequestReportsHowItEnded(outcome: RefundRequestOutcome) async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        await marketplace.setRefundOutcome(outcome)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        #expect(try await center.requestRefund(for: Sample.purchase(42)) == outcome)
        #expect(await marketplace.refundRequestPurchaseIDs == [42])
    }

    @Test func aRepeatedRefundRequestThrows() async {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        await marketplace.setError(.refundAlreadyRequested, for: .refund)
        let center = PurchaseCenter(marketplace: marketplace, now: clock.closure)

        await #expect(throws: PurchaseError.refundAlreadyRequested) {
            try await center.requestRefund(for: Sample.purchase(42))
        }
    }
}
