import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

@Suite("Listening for purchases", .timeLimit(.minutes(1)))
struct ListeningTests {
    let clock = ManualClock(startDate: Sample.start)
    let recorder = EventRecorder()

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: recorder.closure)
    }

    @Test func startingTwiceListensOnce() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)

        await center.start()
        await center.start()

        #expect(await marketplace.updatesCallCount == 1)
    }

    @Test func startingAgainAfterStoppingListensAgain() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)

        await center.start()
        await center.stop()
        await center.start()

        #expect(await marketplace.updatesCallCount == 2)
    }

    @Test func startDeliversAndFinishesVerifiedUnfinishedPurchases() async {
        let left = Sample.purchase(4, of: Sample.coins)
        let tampered = Sample.purchase(5, of: Sample.coins)
        let marketplace = InMemoryMarketplace(unfinished: [.verified(left), .unverified(tampered)], now: { clock.date })
        let center = makeCenter(marketplace)

        await center.start()

        #expect(recorder.deliveredIDs == [4])
        #expect(await marketplace.finishedPurchaseIDs == [4])
        #expect(await marketplace.unfinishedPurchases() == [.unverified(tampered)])
    }

    @Test func startReadsTheEntitlements() async {
        let owned = Sample.purchase(1)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(owned)], now: { clock.date })
        let center = makeCenter(marketplace)
        #expect(await center.entitlements.isEmpty)

        await center.start()

        #expect(await center.entitlements == Entitlements(purchases: [owned]))
    }

    @Test func stoppingWhileStartWaitsForTheMarketplaceDoesntListen() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        await marketplace.hold(.updates)
        let starting = Task { await center.start() }
        #expect(await eventually { await marketplace.heldCallCount(of: .updates) == 1 })

        await center.stop()
        await marketplace.release(.updates)
        await starting.value

        #expect(await eventually { await marketplace.listenerCount == 0 })
        await center.start()
        #expect(await marketplace.updatesCallCount == 2)
        #expect(await marketplace.listenerCount == 1)
    }

    @Test func purchasesSentAfterStoppingAreNotHandled() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        #expect(await marketplace.listenerCount == 1)

        await center.stop()
        #expect(await eventually { await marketplace.listenerCount == 0 })
        await marketplace.send(.verified(Sample.purchase(4)))
        await center.refreshEntitlements()

        #expect(recorder.events.isEmpty)
        #expect(await marketplace.finishedPurchaseIDs.isEmpty)
    }

    @Test func aPurchaseReportedBothUnfinishedAndAsAnUpdateIsDeliveredOnce() async {
        let left = Sample.purchase(4, of: Sample.coins)
        let marketplace = InMemoryMarketplace(unfinished: [.verified(left)], now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(left))
        await marketplace.send(.verified(Sample.purchase(9)))

        #expect(await eventually { await marketplace.finishedPurchaseIDs.last == 9 })
        #expect(recorder.deliveredIDs == [4, 9])
        #expect(await marketplace.finishedPurchaseIDs == [4, 9])
    }

    @Test func anUnverifiedUpdateIsIgnored() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.unverified(Sample.purchase(3, of: Sample.monthly)))
        await marketplace.send(.verified(Sample.purchase(4)))

        #expect(await eventually { await marketplace.finishedPurchaseIDs.last == 4 })
        #expect(await eventually { await center.entitlements.contains(Sample.lifetime.id) })
        #expect(await center.entitlements.productIDs == [Sample.lifetime.id])
        #expect(recorder.deliveredIDs == [4])
        #expect(await marketplace.finishedPurchaseIDs == [4])
    }

    /// The app's server can verify a purchase for itself only in the form the marketplace signed it.
    @Test func aPurchaseReachesTheAppAsTheMarketplaceSignedIt() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(4, signedRepresentation: "header.payload.signature")))

        #expect(await eventually { await marketplace.finishedPurchaseIDs == [4] })
        #expect(recorder.delivered.map(\.signedRepresentation) == ["header.payload.signature"])
        #expect(await center.entitlements.purchase(for: Sample.lifetime.id)?.signedRepresentation
            == "header.payload.signature")
    }

    @Test func aRefundEndsTheEntitlementAndIsSentAsARevocation() async {
        let owned = Sample.purchase(1)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(owned)], now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        #expect(await center.entitlements.contains(Sample.lifetime.id))

        await marketplace.send(.verified(Sample.purchase(1, revokedAt: Sample.start.addingTimeInterval(60))))

        #expect(await eventually { await center.entitlements.isEmpty })
        #expect(recorder.delivered.isEmpty)
        #expect(await eventually { await marketplace.finishedPurchaseIDs == [1] })
        #expect(recorder.revokedIDs == [1])
    }

    @Test func anUpgradeReplacesTheLowerSubscription() async {
        let expiry = Sample.start.addingTimeInterval(30 * 86_400)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: expiry)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(1, of: Sample.monthly, expiresAt: expiry, isUpgraded: true)))
        await marketplace.send(.verified(Sample.purchase(2, of: Sample.yearly, expiresAt: expiry + 365 * 86_400)))

        #expect(await eventually { await marketplace.finishedPurchaseIDs.last == 2 })
        #expect(await eventually { await center.entitlements.productIDs == [Sample.yearly.id] })
        #expect(recorder.deliveredIDs == [2])
        #expect(recorder.revokedIDs.isEmpty)
    }

    @Test func aRedeemedOfferCodeArrivesAsAPurchase() async throws {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        try await center.redeemOfferCode()
        let redeemed = Sample.purchase(
            6,
            of: Sample.monthly,
            expiresAt: Sample.start.addingTimeInterval(30 * 86_400),
            offer: Purchase.Offer(kind: .code, id: "SPRING")
        )
        await marketplace.send(.verified(redeemed))

        #expect(await marketplace.offerCodeRequestCount == 1)
        #expect(await eventually { await center.entitlements.contains(Sample.monthly.id) })
        #expect(await center.entitlements.purchase(for: Sample.monthly.id)?.offer?.kind == .code)
    }

    @Test func anOfferCodeSheetThatCantBeShownThrows() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        await marketplace.setError(.unsupported, for: .offerCode)
        let center = makeCenter(marketplace)

        await #expect(throws: PurchaseError.unsupported) {
            try await center.redeemOfferCode()
        }
    }
}
