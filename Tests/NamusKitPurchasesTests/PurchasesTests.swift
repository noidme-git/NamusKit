import Foundation
import Testing
@testable import NamusKitPurchases

@Suite("Purchasing")
struct PurchasingTests {
    let clock = ManualClock(Sample.start)
    let recorder = DeliveryRecorder()

    func makePurchases(_ marketplace: InMemoryMarketplace) -> Purchases {
        Purchases(marketplace: marketplace, now: clock.closure, deliver: recorder.closure)
    }

    @Test func aVerifiedPurchaseIsDeliveredFinishedAndEntitled() async throws {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = makePurchases(marketplace)

        let outcome = await purchases.purchase(Sample.lifetime)

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.productID == Sample.lifetime.id)
        #expect(recorder.deliveredIDs == [purchase.id])
        #expect(await marketplace.finishedPurchaseIDs == [purchase.id])
        #expect(await marketplace.unfinishedPurchases().isEmpty)
        #expect(await purchases.entitlements.contains(Sample.lifetime.id))
    }

    @Test func anUnverifiedPurchaseFailsAndGrantsNothing() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        await marketplace.setPurchaseBehavior(.completeUnverified)
        let purchases = makePurchases(marketplace)

        #expect(await purchases.purchase(Sample.lifetime) == .failed(.verificationFailed))
        #expect(recorder.delivered.isEmpty)
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
        #expect(await purchases.entitlements.isEmpty)
    }

    @Test func aPendingPurchaseIsReportedAndNothingIsFinished() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        await marketplace.setPurchaseBehavior(.pending)
        let purchases = makePurchases(marketplace)

        #expect(await purchases.purchase(Sample.lifetime) == .pending)
        #expect(recorder.delivered.isEmpty)
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
        #expect(await purchases.entitlements.isEmpty)
    }

    @Test func anApprovedPendingPurchaseArrivesThroughTheListener() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        await marketplace.setPurchaseBehavior(.pending)
        let purchases = makePurchases(marketplace)
        await purchases.start()
        _ = await purchases.purchase(Sample.lifetime)

        await marketplace.send(.verified(Sample.purchase(7)))

        #expect(await eventually { await purchases.entitlements.contains(Sample.lifetime.id) })
        #expect(recorder.deliveredIDs == [7])
        #expect(await marketplace.finishedPurchaseIDs == [7])
    }

    @Test(arguments: [
        InMemoryMarketplace.PurchaseBehavior.cancel,
        .fail(.cancelled),
    ])
    func closingThePaymentSheetIsCancelledNotFailed(behavior: InMemoryMarketplace.PurchaseBehavior) async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        await marketplace.setPurchaseBehavior(behavior)
        let purchases = makePurchases(marketplace)

        #expect(await purchases.purchase(Sample.lifetime) == .cancelled)
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
    }

    @Test func aMarketplaceFailureIsReportedAsIs() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        await marketplace.setPurchaseBehavior(.fail(.networkUnavailable))
        let purchases = makePurchases(marketplace)

        let outcome = await purchases.purchase(Sample.lifetime)

        #expect(outcome == .failed(.networkUnavailable))
        #expect(PurchaseError.networkUnavailable.isRetryable)
    }

    @Test func aProductTheMarketplaceDoesntSellFails() async {
        let marketplace = InMemoryMarketplace(products: [Sample.coins], now: clock.closure)
        let purchases = makePurchases(marketplace)

        #expect(await purchases.purchase(Sample.lifetime) == .failed(.productUnavailable))
    }

    @Test func paymentsRestrictedOnTheDeviceFailThePurchase() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        await marketplace.setCanMakePayments(false)
        let purchases = makePurchases(marketplace)

        #expect(await purchases.canMakePayments == false)
        #expect(await purchases.purchase(Sample.lifetime) == .failed(.paymentsNotAllowed))
    }

    @Test(arguments: [0, -1])
    func aQuantityBelowOneFailsWithoutAskingTheMarketplace(quantity: Int) async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = makePurchases(marketplace)

        let outcome = await purchases.purchase(Sample.coins, options: PurchaseOptions(quantity: quantity))

        #expect(outcome == .failed(.invalidQuantity))
        #expect(await marketplace.purchaseRequests.isEmpty)
    }

    @Test func theOptionsGoToTheMarketplace() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = makePurchases(marketplace)
        let token = UUID()
        let options = PurchaseOptions(quantity: 3, appAccountToken: token)

        let outcome = await purchases.purchase(Sample.coins, options: options)

        #expect(await marketplace.purchaseRequests == [.init(productID: Sample.coins.id, options: options)])
        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.quantity == 3)
        #expect(purchase.appAccountToken == token)
    }

    @Test func aConsumableIsDeliveredButNeverEntitled() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = makePurchases(marketplace)

        _ = await purchases.purchase(Sample.coins)

        #expect(recorder.delivered.map(\.productID) == [Sample.coins.id])
        #expect(await marketplace.finishedPurchaseIDs.count == 1)
        #expect(await purchases.entitlements.isEmpty)
    }

    @Test func aPurchaseThatCantBeDeliveredStaysUnfinishedAndIsDeliveredOnRestore() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = makePurchases(marketplace)
        recorder.setFailing(true)

        let outcome = await purchases.purchase(Sample.coins)

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
        #expect(await marketplace.unfinishedPurchases() == [.verified(purchase)])

        recorder.setFailing(false)
        try? await purchases.restore()

        #expect(recorder.deliveredIDs == [purchase.id])
        #expect(await marketplace.finishedPurchaseIDs == [purchase.id])
    }

    @Test func productsComeInTheOrderAskedOnceEachWithoutUnknownOnes() async throws {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = makePurchases(marketplace)

        let products = try await purchases.products(for: ["pro.yearly", "unknown", "lifetime", "pro.yearly"])

        #expect(products.map(\.id) == ["pro.yearly", "lifetime"])
        #expect(try await purchases.products(for: []).isEmpty)
    }

    @Test func aFailureToLoadProductsIsThrown() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        await marketplace.setError(.storeUnavailable, for: .products)
        let purchases = makePurchases(marketplace)

        await #expect(throws: PurchaseError.storeUnavailable) {
            try await purchases.products(for: ["lifetime"])
        }
    }
}

@Suite("Listening for purchases")
struct ListeningTests {
    let clock = ManualClock(Sample.start)
    let recorder = DeliveryRecorder()

    func makePurchases(_ marketplace: InMemoryMarketplace) -> Purchases {
        Purchases(marketplace: marketplace, now: clock.closure, deliver: recorder.closure)
    }

    @Test func startingTwiceListensOnce() async {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let purchases = makePurchases(marketplace)

        await purchases.start()
        await purchases.start()

        #expect(await marketplace.updatesCallCount == 1)
    }

    @Test func startingAgainAfterStoppingListensAgain() async {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let purchases = makePurchases(marketplace)

        await purchases.start()
        await purchases.stop()
        await purchases.start()

        #expect(await marketplace.updatesCallCount == 2)
    }

    @Test func startDeliversAndFinishesVerifiedUnfinishedPurchases() async {
        let left = Sample.purchase(4, of: Sample.coins)
        let tampered = Sample.purchase(5, of: Sample.coins)
        let marketplace = InMemoryMarketplace(unfinished: [.verified(left), .unverified(tampered)], now: clock.closure)
        let purchases = makePurchases(marketplace)

        await purchases.start()

        #expect(recorder.deliveredIDs == [4])
        #expect(await marketplace.finishedPurchaseIDs == [4])
        #expect(await marketplace.unfinishedPurchases() == [.unverified(tampered)])
    }

    @Test func startReadsTheEntitlements() async {
        let owned = Sample.purchase(1)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(owned)], now: clock.closure)
        let purchases = makePurchases(marketplace)
        #expect(await purchases.entitlements.isEmpty)

        await purchases.start()

        #expect(await purchases.entitlements == Entitlements(purchases: [owned]))
    }

    @Test func aPurchaseReportedBothUnfinishedAndAsAnUpdateIsDeliveredOnce() async {
        let left = Sample.purchase(4, of: Sample.coins)
        let marketplace = InMemoryMarketplace(unfinished: [.verified(left)], now: clock.closure)
        let purchases = makePurchases(marketplace)
        await purchases.start()

        await marketplace.send(.verified(left))
        await marketplace.send(.verified(Sample.purchase(9)))

        #expect(await eventually { await purchases.entitlements.contains(Sample.lifetime.id) })
        #expect(recorder.deliveredIDs == [4, 9])
    }

    @Test func anUnverifiedUpdateIsIgnored() async {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let purchases = makePurchases(marketplace)
        await purchases.start()

        await marketplace.send(.unverified(Sample.purchase(3, of: Sample.monthly)))
        await marketplace.send(.verified(Sample.purchase(4)))

        #expect(await eventually { await purchases.entitlements.contains(Sample.lifetime.id) })
        #expect(await purchases.entitlements.productIDs == [Sample.lifetime.id])
        #expect(recorder.deliveredIDs == [4])
        #expect(await marketplace.finishedPurchaseIDs == [4])
    }

    @Test func aRefundEndsTheEntitlementAndIsFinishedWithoutDelivery() async {
        let owned = Sample.purchase(1)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(owned)], now: clock.closure)
        let purchases = makePurchases(marketplace)
        await purchases.start()
        #expect(await purchases.entitlements.contains(Sample.lifetime.id))

        await marketplace.send(.verified(Sample.purchase(1, revokedAt: Sample.start.addingTimeInterval(60))))

        #expect(await eventually { await purchases.entitlements.isEmpty })
        #expect(recorder.delivered.isEmpty)
        #expect(await eventually { await marketplace.finishedPurchaseIDs == [1] })
    }

    @Test func anUpgradeReplacesTheLowerSubscription() async {
        let expiry = Sample.start.addingTimeInterval(30 * 86_400)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: expiry)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: clock.closure)
        let purchases = makePurchases(marketplace)
        await purchases.start()

        await marketplace.send(.verified(Sample.purchase(1, of: Sample.monthly, expiresAt: expiry, isUpgraded: true)))
        await marketplace.send(.verified(Sample.purchase(2, of: Sample.yearly, expiresAt: expiry + 365 * 86_400)))

        #expect(await eventually { await purchases.entitlements.productIDs == [Sample.yearly.id] })
        #expect(recorder.deliveredIDs == [2])
    }

    @Test func aRedeemedOfferCodeArrivesAsAPurchase() async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let purchases = makePurchases(marketplace)
        await purchases.start()

        try await purchases.redeemOfferCode()
        let redeemed = Sample.purchase(
            6,
            of: Sample.monthly,
            expiresAt: Sample.start.addingTimeInterval(30 * 86_400),
            offer: Purchase.Offer(kind: .code, id: "SPRING")
        )
        await marketplace.send(.verified(redeemed))

        #expect(await marketplace.offerCodeRequestCount == 1)
        #expect(await eventually { await purchases.entitlements.contains(Sample.monthly.id) })
        #expect(await purchases.entitlements.purchase(for: Sample.monthly.id)?.offer?.kind == .code)
    }

    @Test func anOfferCodeSheetThatCantBeShownThrows() async {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        await marketplace.setError(.unsupported, for: .offerCode)
        let purchases = makePurchases(marketplace)

        await #expect(throws: PurchaseError.unsupported) {
            try await purchases.redeemOfferCode()
        }
    }
}

@Suite("Entitlements over time")
struct EntitlementUpdatesTests {
    let clock = ManualClock(Sample.start)

    @Test func aSubscriptionLeavesTheEntitlementsWhenItExpires() async {
        let expiry = Sample.start.addingTimeInterval(3_600)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: expiry)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: clock.closure)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)
        await purchases.start()
        #expect(await purchases.entitlements.contains(Sample.monthly.id))

        clock.advance(by: 3_599)
        #expect(await purchases.entitlements.contains(Sample.monthly.id))

        clock.advance(by: 1)
        #expect(await purchases.entitlements.isEmpty)
    }

    @Test func refreshingLeavesOutWhatDoesntGrantAccess() async {
        let entitlements: [Verification<Purchase>] = [
            .verified(Sample.purchase(1)),
            .unverified(Sample.purchase(2, of: Sample.monthly, expiresAt: Sample.start + 86_400)),
            .verified(Sample.purchase(3, of: Sample.yearly, expiresAt: Sample.start - 1)),
        ]
        let marketplace = InMemoryMarketplace(entitlements: entitlements, now: clock.closure)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        await purchases.refreshEntitlements()

        #expect(await purchases.entitlements.productIDs == [Sample.lifetime.id])
    }

    @Test func updatesStartWithTheCurrentEntitlementsThenOnlyChanges() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)
        var updates = await purchases.entitlementUpdates().makeAsyncIterator()

        let first = await updates.next()
        #expect(first == Entitlements.none)

        await purchases.refreshEntitlements()          // unchanged: nothing sent
        _ = await purchases.purchase(Sample.lifetime)  // changed

        let next = await updates.next()
        #expect(next?.productIDs == [Sample.lifetime.id])
    }

    @Test func everyReaderGetsTheChanges() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)
        var first = await purchases.entitlementUpdates().makeAsyncIterator()
        var second = await purchases.entitlementUpdates().makeAsyncIterator()
        _ = await first.next()
        _ = await second.next()

        _ = await purchases.purchase(Sample.lifetime)

        let firstChange = await first.next()
        let secondChange = await second.next()
        #expect(firstChange?.contains(Sample.lifetime.id) == true)
        #expect(secondChange?.contains(Sample.lifetime.id) == true)
    }

    @Test func aReaderThatFallsBehindGetsTheNewest() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)
        var updates = await purchases.entitlementUpdates().makeAsyncIterator()

        _ = await purchases.purchase(Sample.lifetime)
        _ = await purchases.purchase(Sample.monthly)

        let newest = await updates.next()
        #expect(newest?.productIDs == [Sample.lifetime.id, Sample.monthly.id])
    }
}

@Suite("Subscriptions, restore and refunds")
struct SubscriptionStatusTests {
    let clock = ManualClock(Sample.start)

    func subscription(_ state: Subscription.State, id: UInt64, expiresIn days: Double,
                      ownership: Purchase.Ownership = .purchased) -> Subscription {
        Subscription(
            state: state,
            latestPurchase: Sample.purchase(
                id,
                of: Sample.monthly,
                expiresAt: Sample.start + days * 86_400,
                ownership: ownership
            ),
            renewal: Subscription.Renewal(willAutoRenew: state == .subscribed)
        )
    }

    @Test func theSubscriptionWithTheMostAccessIsChosen() async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let own = subscription(.expired, id: 1, expiresIn: 90)
        let shared = subscription(.subscribed, id: 2, expiresIn: 10, ownership: .familyShared)
        await marketplace.setSubscriptions([.verified(own), .verified(shared)], inGroup: "pro")
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        let chosen = try await purchases.subscription(inGroup: "pro")

        #expect(chosen == shared)
        #expect(chosen?.isActive == true)
    }

    @Test func betweenEqualStatesTheOneThatEndsLaterIsChosen() async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let sooner = subscription(.inGracePeriod, id: 1, expiresIn: 5)
        let later = subscription(.inGracePeriod, id: 2, expiresIn: 6)
        await marketplace.setSubscriptions([.verified(sooner), .verified(later)], inGroup: "pro")
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        #expect(try await purchases.subscription(inGroup: "pro") == later)
    }

    @Test func anUnverifiedSubscriptionIsLeftOut() async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        let tampered = subscription(.subscribed, id: 1, expiresIn: 300)
        let real = subscription(.inBillingRetry, id: 2, expiresIn: -1)
        await marketplace.setSubscriptions([.unverified(tampered), .verified(real)], inGroup: "pro")
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        let chosen = try await purchases.subscription(inGroup: "pro")

        #expect(chosen == real)
        #expect(chosen?.isActive == false)
    }

    @Test func aGroupWithoutSubscriptionsHasNone() async throws {
        let purchases = Purchases(marketplace: InMemoryMarketplace(now: clock.closure), now: clock.closure)

        #expect(try await purchases.subscription(inGroup: "pro") == nil)
    }

    @Test func aFailureToReadSubscriptionsIsThrown() async {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        await marketplace.setError(.networkUnavailable, for: .subscriptions)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        await #expect(throws: PurchaseError.networkUnavailable) {
            try await purchases.subscription(inGroup: "pro")
        }
    }

    @Test func restoreSyncsAndReadsTheEntitlements() async throws {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))], now: clock.closure)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        try await purchases.restore()

        #expect(await marketplace.syncCount == 1)
        #expect(await purchases.entitlements.contains(Sample.lifetime.id))
    }

    @Test func aCancelledRestoreThrowsAndChangesNothing() async {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))], now: clock.closure)
        await marketplace.setError(.cancelled, for: .sync)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        await #expect(throws: PurchaseError.cancelled) {
            try await purchases.restore()
        }
        #expect(await purchases.entitlements.isEmpty)
    }

    @Test(arguments: RefundRequestOutcome.allCases)
    func aRefundRequestReportsHowItEnded(outcome: RefundRequestOutcome) async throws {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        await marketplace.setRefundOutcome(outcome)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        #expect(try await purchases.requestRefund(for: Sample.purchase(42)) == outcome)
        #expect(await marketplace.refundRequestPurchaseIDs == [42])
    }

    @Test func aRepeatedRefundRequestThrows() async {
        let marketplace = InMemoryMarketplace(now: clock.closure)
        await marketplace.setError(.refundAlreadyRequested, for: .refund)
        let purchases = Purchases(marketplace: marketplace, now: clock.closure)

        await #expect(throws: PurchaseError.refundAlreadyRequested) {
            try await purchases.requestRefund(for: Sample.purchase(42))
        }
    }
}
