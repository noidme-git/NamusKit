import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

@Suite("Entitlements over time")
struct EntitlementUpdatesTests {
    let clock = ManualClock(startDate: Sample.start)

    @Test func aSubscriptionLeavesTheEntitlementsWhenItExpires() async {
        let expiry = Sample.start.addingTimeInterval(3_600)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: expiry)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        await center.start()
        #expect(await center.entitlements.contains(Sample.monthly.id))

        clock.advance(by: .seconds(3_599))
        #expect(await center.entitlements.contains(Sample.monthly.id))

        clock.advance(by: .seconds(1))
        #expect(await center.entitlements.isEmpty)
    }

    @Test func refreshingKeepsEveryVerifiedEntitlementTheMarketplaceReports() async {
        let entitlements: [Verification<Purchase>] = [
            .verified(Sample.purchase(1)),
            .unverified(Sample.purchase(2, of: Sample.monthly, expiresAt: Sample.start + 86_400)),
            .verified(Sample.purchase(3, of: Sample.yearly, expiresAt: Sample.start - 1))
        ]
        let marketplace = InMemoryMarketplace(entitlements: entitlements, now: { clock.date })
        await marketplace.setInGracePeriod(true, productID: Sample.yearly.id)
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        await center.refreshEntitlements()

        #expect(await center.entitlements.productIDs == [Sample.lifetime.id, Sample.yearly.id])
    }

    @Test func aSubscriptionInAGracePeriodStaysUntilTheMarketplaceDropsIt() async {
        let expired = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start - 86_400)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(expired)], now: { clock.date })
        await marketplace.setInGracePeriod(true, productID: Sample.monthly.id)
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        await center.refreshEntitlements()
        #expect(await center.entitlements.contains(Sample.monthly.id))

        clock.advance(by: .seconds(86_400))
        #expect(await center.entitlements.contains(Sample.monthly.id))

        await marketplace.setInGracePeriod(false, productID: Sample.monthly.id)
        await center.refreshEntitlements()
        #expect(await center.entitlements.isEmpty)
    }

    @Test(.timeLimit(.minutes(1)))
    func theEndOfAGracePeriodReachesTheEntitlementsWithoutARefresh() async {
        let expired = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start - 86_400)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(expired)], now: { clock.date })
        await marketplace.setInGracePeriod(true, productID: Sample.monthly.id)
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        await center.start()
        var updates = await center.entitlementUpdates().makeAsyncIterator()
        #expect(await updates.next()?.contains(Sample.monthly.id) == true)

        // The App Store creates no purchase when a grace period ends: it reports the subscription's new state.
        await marketplace.setInGracePeriod(false, productID: Sample.monthly.id)
        let lapsed = GroupSubscription(state: .inBillingRetry, latestPurchase: expired)
        await marketplace.setSubscriptions([.verified(lapsed)], inGroup: "pro")

        #expect(await updates.next()?.isEmpty == true)
    }

    @Test func aNonRenewingPurchaseNeverGrantsByItselfButIsListedForTheApp() async {
        let pass = Sample.purchase(1, of: Sample.seasonPass, purchasedAt: Sample.start - 400 * 86_400)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(pass)], now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        await center.refreshEntitlements()

        let entitlements = await center.entitlements
        #expect(!entitlements.contains(Sample.seasonPass.id))
        #expect(entitlements.nonRenewingPurchases == [pass])
    }

    @Test(.timeLimit(.minutes(1)))
    func updatesStartWithTheCurrentEntitlementsThenOnlyChanges() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        var center: PurchaseCenter? = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        var updates = await center?.entitlementUpdates().makeAsyncIterator()

        let first = await updates?.next()
        #expect(first == Entitlements.empty)

        _ = await center?.purchase(Sample.lifetime)
        let changed = await updates?.next()
        #expect(changed?.productIDs == [Sample.lifetime.id])

        await center?.refreshEntitlements()    // unchanged: nothing sent
        center = nil                           // ends the updates once what was sent is read

        let afterUnchanged = await updates?.next()
        #expect(afterUnchanged == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func aSubscriptionThatEndsReachesTheUpdates() async {
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start + 3_600)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        await center.start()
        var updates = await center.entitlementUpdates().makeAsyncIterator()
        let first = await updates.next()
        #expect(first?.contains(Sample.monthly.id) == true)

        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3_600))

        let next = await updates.next()
        #expect(next == Entitlements.empty)
    }

    @Test(.timeLimit(.minutes(1)))
    func aRenewalAtTheEndOfAPeriodKeepsTheSubscriptionAndWatchesTheNextEnd() async {
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start + 3_600)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        await center.start()
        await clock.waitForSleepers(count: 1)

        let renewal = Sample.purchase(2, of: Sample.monthly, expiresAt: Sample.start + 7_200)
        await marketplace.send(.verified(renewal))
        #expect(await eventually { await center.entitlements.purchase(for: Sample.monthly.id) == renewal })
        await clock.waitForSleepers(count: 1)     // the watch for the renewal's end replaced the first one
        clock.advance(by: .seconds(3_600))

        #expect(await center.entitlements.contains(Sample.monthly.id))
        clock.advance(by: .seconds(3_600))
        #expect(await eventually { await center.entitlements.isEmpty })
    }

    @Test func stoppingStopsWatchingForTheEndOfAPeriod() async {
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start + 3_600)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        await center.start()
        await clock.waitForSleepers(count: 1)

        await center.stop()

        #expect(await eventually { clock.sleeperCount == 0 })
    }

    @Test func aSlowReadNeverOverwritesANewerOne() async {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))], now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        await marketplace.hold(.entitlements)
        let slow = Task { await center.refreshEntitlements() }
        #expect(await eventually { await marketplace.heldCallCount(of: .entitlements) == 1 })

        await marketplace.send(.verified(Sample.purchase(1, revokedAt: Sample.start)))
        await center.refreshEntitlements()
        await marketplace.release(.entitlements)
        await slow.value

        #expect(await center.entitlements.isEmpty)
    }

    /// The marketplace answers with what held when the read began, so a period that ends during the read has ended.
    @Test func aPeriodThatEndsDuringTheFirstReadEndsTheSubscription() async {
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start + 3_600)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        await marketplace.hold(.entitlements)
        let starting = Task { await center.start() }
        #expect(await eventually { await marketplace.heldCallCount(of: .entitlements) == 1 })

        clock.advance(by: .seconds(3_600))
        await marketplace.release(.entitlements)
        await starting.value

        #expect(await center.entitlements.isEmpty)
    }

    @Test func everyReaderGetsTheChanges() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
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
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
        var updates = await center.entitlementUpdates().makeAsyncIterator()

        _ = await center.purchase(Sample.lifetime)
        _ = await center.purchase(Sample.monthly)

        let newest = await updates.next()
        #expect(newest?.productIDs == [Sample.lifetime.id, Sample.monthly.id])
    }
}

@Suite("Subscriptions, restore and refunds")
struct SubscriptionStatusTests {
    let clock = ManualClock(startDate: Sample.start)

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
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let own = subscription(.expired, id: 1, expiresIn: 90)
        let shared = subscription(.subscribed, id: 2, expiresIn: 10, ownership: .familyShared)
        await marketplace.setSubscriptions([.verified(own), .verified(shared)], inGroup: "pro")
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        let chosen = try await center.subscription(inGroup: "pro")

        #expect(chosen == shared)
        #expect(chosen?.isActive == true)
    }

    @Test func betweenEqualStatesTheOneThatEndsLaterIsChosen() async throws {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let sooner = subscription(.inGracePeriod, id: 1, expiresIn: 5)
        let later = subscription(.inGracePeriod, id: 2, expiresIn: 6)
        await marketplace.setSubscriptions([.verified(sooner), .verified(later)], inGroup: "pro")
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        #expect(try await center.subscription(inGroup: "pro") == later)
    }

    @Test func anUnverifiedSubscriptionIsLeftOut() async throws {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let tampered = subscription(.subscribed, id: 1, expiresIn: 300)
        let real = subscription(.inBillingRetry, id: 2, expiresIn: -1)
        await marketplace.setSubscriptions([.unverified(tampered), .verified(real)], inGroup: "pro")
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        let chosen = try await center.subscription(inGroup: "pro")

        #expect(chosen == real)
        #expect(chosen?.isActive == false)
    }

    @Test func aGroupWithoutSubscriptionsHasNone() async throws {
        let center = PurchaseCenter(
            marketplace: InMemoryMarketplace(now: { clock.date }),
            clock: clock,
            now: { clock.date }
        )

        #expect(try await center.subscription(inGroup: "pro") == nil)
    }

    @Test func aFailureToReadSubscriptionsIsThrown() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        await marketplace.setError(.networkUnavailable, for: .subscriptions)
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        await #expect(throws: PurchaseError.networkUnavailable) {
            try await center.subscription(inGroup: "pro")
        }
    }

    @Test func restoreSyncsAndReadsTheEntitlements() async throws {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))], now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        try await center.restore()

        #expect(await marketplace.syncCount == 1)
        #expect(await center.entitlements.contains(Sample.lifetime.id))
    }

    @Test func aCancelledRestoreThrowsAndChangesNothing() async {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))], now: { clock.date })
        await marketplace.setError(.cancelled, for: .sync)
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        await #expect(throws: PurchaseError.cancelled) {
            try await center.restore()
        }
        #expect(await center.entitlements.isEmpty)
    }

    @Test(arguments: RefundRequestOutcome.allCases)
    func aRefundRequestReportsHowItEnded(outcome: RefundRequestOutcome) async throws {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        await marketplace.setRefundOutcome(outcome)
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        #expect(try await center.requestRefund(for: Sample.purchase(42)) == outcome)
        #expect(await marketplace.refundRequestPurchaseIDs == [42])
    }

    @Test func aRepeatedRefundRequestThrows() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        await marketplace.setError(.refundAlreadyRequested, for: .refund)
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        await #expect(throws: PurchaseError.refundAlreadyRequested) {
            try await center.requestRefund(for: Sample.purchase(42))
        }
    }
}
