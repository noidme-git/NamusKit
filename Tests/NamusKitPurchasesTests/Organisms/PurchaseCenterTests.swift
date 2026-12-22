import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

@Suite("Purchasing")
struct PurchasingTests {
    let clock = ManualClock(startDate: Sample.start)
    let recorder = EventRecorder()

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: recorder.closure)
    }

    @Test func aVerifiedPurchaseIsDeliveredFinishedAndEntitled() async throws {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)

        let outcome = await center.purchase(Sample.lifetime)

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.productID == Sample.lifetime.id)
        #expect(recorder.deliveredIDs == [purchase.id])
        #expect(await marketplace.finishedPurchaseIDs == [purchase.id])
        #expect(await marketplace.unfinishedPurchases().isEmpty)
        #expect(await center.entitlements.contains(Sample.lifetime.id))
    }

    @Test func anUnverifiedPurchaseFailsAndGrantsNothing() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.setPurchaseBehavior(.completeUnverified)
        let center = makeCenter(marketplace)

        #expect(await center.purchase(Sample.lifetime) == .failed(.verificationFailed))
        #expect(recorder.delivered.isEmpty)
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
        #expect(await center.entitlements.isEmpty)
    }

    @Test func aPendingPurchaseIsReportedAndNothingIsFinished() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.setPurchaseBehavior(.pending)
        let center = makeCenter(marketplace)

        #expect(await center.purchase(Sample.lifetime) == .pending)
        #expect(recorder.delivered.isEmpty)
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
        #expect(await center.entitlements.isEmpty)
    }

    @Test func anApprovedPendingPurchaseArrivesThroughTheListener() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.setPurchaseBehavior(.pending)
        let center = makeCenter(marketplace)
        await center.start()
        _ = await center.purchase(Sample.lifetime)

        await marketplace.send(.verified(Sample.purchase(7)))

        #expect(await eventually { await center.entitlements.contains(Sample.lifetime.id) })
        #expect(recorder.deliveredIDs == [7])
        #expect(await marketplace.finishedPurchaseIDs == [7])
    }

    @Test(arguments: [true, false])
    func closingThePaymentSheetIsCancelledNotFailed(closedAsAnError: Bool) async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        if closedAsAnError {
            await marketplace.setError(.cancelled, for: .purchase)
        } else {
            await marketplace.setPurchaseBehavior(.cancel)
        }
        let center = makeCenter(marketplace)

        #expect(await center.purchase(Sample.lifetime) == .cancelled)
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
    }

    @Test func aMarketplaceFailureIsReportedAsIsAndChargesNothing() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.setError(.networkUnavailable, for: .purchase)
        let center = makeCenter(marketplace)

        let outcome = await center.purchase(Sample.lifetime)

        #expect(outcome == .failed(.networkUnavailable))
        #expect(PurchaseError.networkUnavailable.isRetryable)
        #expect(await marketplace.unfinishedPurchases().isEmpty)
        await marketplace.setError(nil, for: .purchase)
        #expect(await center.purchase(Sample.lifetime) == .purchased(Sample.purchase(1)))
    }

    @Test func aProductTheMarketplaceDoesntSellFails() async {
        let marketplace = InMemoryMarketplace(products: [Sample.coins], now: { clock.date })
        let center = makeCenter(marketplace)

        #expect(await center.purchase(Sample.lifetime) == .failed(.productUnavailable))
    }

    @Test func paymentsRestrictedOnTheDeviceFailThePurchase() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.setCanMakePayments(false)
        let center = makeCenter(marketplace)

        #expect(await center.canMakePayments == false)
        #expect(await center.purchase(Sample.lifetime) == .failed(.paymentsNotAllowed))
    }

    @Test(arguments: [0, -1])
    func aQuantityBelowOneFailsWithoutAskingTheMarketplace(quantity: Int) async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)

        let outcome = await center.purchase(Sample.coins, options: PurchaseOptions(quantity: quantity))

        #expect(outcome == .failed(.invalidQuantity))
        #expect(await marketplace.purchaseRequests.isEmpty)
    }

    @Test func theOptionsGoToTheMarketplace() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)
        let token = UUID()
        let options = PurchaseOptions(quantity: 3, appAccountToken: token)

        let outcome = await center.purchase(Sample.coins, options: options)

        #expect(await marketplace.purchaseRequests == [.init(productID: Sample.coins.id, options: options)])
        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.quantity == 3)
        #expect(purchase.appAccountToken == token)
    }

    @Test func aConsumableIsDeliveredButNeverEntitled() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)

        _ = await center.purchase(Sample.coins)

        #expect(recorder.delivered.map(\.productID) == [Sample.coins.id])
        #expect(await marketplace.finishedPurchaseIDs.count == 1)
        #expect(await center.entitlements.isEmpty)
    }

    @Test func aPurchaseThatCantBeDeliveredStaysUnfinishedAndIsDeliveredOnRestore() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)
        recorder.setFailing(true)

        let outcome = await center.purchase(Sample.coins)

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
        #expect(await marketplace.unfinishedPurchases() == [.verified(purchase)])

        recorder.setFailing(false)
        try? await center.restore()

        #expect(recorder.deliveredIDs == [purchase.id])
        #expect(await marketplace.finishedPurchaseIDs == [purchase.id])
    }

    @Test func productsComeInTheOrderAskedOnceEachWithoutUnknownOnes() async throws {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)

        let products = try await center.products(for: ["pro.yearly", "unknown", "lifetime", "pro.yearly"])

        #expect(products.map(\.id) == ["pro.yearly", "lifetime"])
        #expect(try await center.products(for: []).isEmpty)
    }

    @Test func productsComeInTheOrderAskedWhateverTheMarketplaceReturns() async throws {
        let base = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let marketplace = WrappedMarketplace(base, reversesProducts: true)
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })

        let products = try await center.products(for: ["lifetime", "coins", "pro.monthly"])

        #expect(products.map(\.id) == ["lifetime", "coins", "pro.monthly"])
    }

    @Test(.timeLimit(.minutes(1)))
    func aPurchaseBeingHandledIsWaitedForAndHandledOnce() async {
        let gate = Gate()
        let recorder = recorder
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }) { event in
            await gate.pass()
            try await recorder.closure(event)
        }
        await center.start()
        // The purchase the marketplace is about to complete, already arriving through the listener.
        await marketplace.send(.verified(Sample.purchase(1, purchasedAt: clock.date)))
        #expect(await eventually { await gate.waiterCount == 1 })

        let buying = Task {
            let outcome = await center.purchase(Sample.lifetime)
            return (outcome, recorder.deliveredIDs)
        }
        #expect(await eventually { await marketplace.purchaseRequests.count == 1 })
        await gate.open()
        let (outcome, deliveredWhenReturned) = await buying.value

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.id == 1)
        #expect(deliveredWhenReturned == [1])
        #expect(recorder.deliveredIDs == [1])
        #expect(await marketplace.finishedPurchaseIDs == [1])
    }

    @Test func aRefundedConsumableIsSentAsARevocationOnce() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        guard case .purchased(let coins) = await center.purchase(Sample.coins) else {
            Issue.record("Expected a purchase")
            return
        }

        var refunded = coins
        refunded.revocationDate = clock.date
        await marketplace.send(.verified(refunded))
        await marketplace.send(.verified(refunded))
        await marketplace.send(.verified(Sample.purchase(9)))

        // Each update is handled in turn, so once the last is finished the others were handled.
        #expect(await eventually { await marketplace.finishedPurchaseIDs.last == 9 })
        #expect(recorder.events == [.purchased(coins), .revoked(refunded), .purchased(Sample.purchase(9))])
        #expect(await marketplace.finishedPurchaseIDs == [coins.id, coins.id, 9])
    }

    @Test func aRevocationThatCantBeHandledIsHandledAgainOnRestore() async throws {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        guard case .purchased(let coins) = await center.purchase(Sample.coins) else {
            Issue.record("Expected a purchase")
            return
        }
        var refunded = coins
        refunded.revocationDate = clock.date
        recorder.setFailing(true)

        await marketplace.send(.verified(refunded))
        #expect(await eventually { recorder.failureCount == 1 })
        #expect(await marketplace.unfinishedPurchases() == [.verified(refunded)])
        recorder.setFailing(false)
        try await center.restore()

        #expect(recorder.revokedIDs == [coins.id])
        #expect(await marketplace.unfinishedPurchases().isEmpty)
    }

    @Test func aRestoreThatArrivesWhileAFailingAttemptRunsHandlesTheEventItself() async throws {
        let base = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let marketplace = WrappedMarketplace(base)
        let gate = Gate()
        let revocationAttempts = Counter()
        let recorder = recorder
        // The first attempt at the revocation waits at the gate, then fails.
        let center = PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }) { event in
            if case .revoked = event, revocationAttempts.increment() == 1 {
                await gate.pass()
                throw EventRecorder.Failure()
            }
            try await recorder.closure(event)
        }
        await center.start()
        guard case .purchased(let coins) = await center.purchase(Sample.coins) else {
            Issue.record("Expected a purchase")
            return
        }
        var refunded = coins
        refunded.revocationDate = clock.date
        await base.send(.verified(refunded))
        #expect(await eventually { await gate.waiterCount == 1 })

        let reads = marketplace.unfinishedReadCount
        let restoring = Task { try await center.restore() }
        // The restore reads the unfinished purchases, finds the revocation being handled, and waits for it.
        #expect(await eventually { marketplace.unfinishedReadCount > reads })
        // Lets the restore go on from the read to the wait; it's correct whichever comes first, but before the fix
        // only this order lost the event.
        for _ in 0..<100 { await Task.yield() }
        await gate.open()
        try await restoring.value

        #expect(revocationAttempts.value == 2)
        #expect(recorder.revokedIDs == [coins.id])
        #expect(await base.unfinishedPurchases().isEmpty)
    }

    @Test func aFailureToLoadProductsIsThrown() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        await marketplace.setError(.marketplaceUnavailable, for: .products)
        let center = makeCenter(marketplace)

        await #expect(throws: PurchaseError.marketplaceUnavailable) {
            try await center.products(for: ["lifetime"])
        }
    }
}
