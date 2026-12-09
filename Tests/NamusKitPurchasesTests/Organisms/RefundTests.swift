import Foundation
import Testing
@testable import NamusKitPurchases

/// Refunds and revocations as the App Store sends them: a refund of the whole purchase or a share of it, and a refund
/// the App Store reverses later.
@Suite("Refunds and revocations")
struct RefundTests {
    let clock = ManualClock(Sample.start)
    let recorder = EventRecorder()

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: clock.closure, handle: recorder.closure)
    }

    @Test func aReversedRefundGivesThePurchaseBack() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let center = makeCenter(marketplace)
        await center.start()
        let coins = Sample.purchase(4, of: Sample.coins)

        await marketplace.send(.verified(coins))
        #expect(await eventually { recorder.deliveredIDs == [4] })
        await marketplace.send(.verified(Sample.purchase(4, of: Sample.coins, revokedAt: Sample.start + 60)))
        #expect(await eventually { recorder.revokedIDs == [4] })
        await marketplace.send(.verified(coins))

        #expect(await eventually { recorder.deliveredIDs == [4, 4] })
        #expect(recorder.events.map(\.logName) == ["purchased", "revoked", "purchased"])
    }

    @Test func aReversedRefundOfAProductThatLastsEntitlesAgain() async {
        let owned = Sample.purchase(1)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(owned)], now: clock.closure)
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(1, revokedAt: Sample.start + 60)))
        #expect(await eventually { await center.entitlements.isEmpty })
        await marketplace.send(.verified(owned))

        #expect(await eventually { await center.entitlements.contains(Sample.lifetime.id) })
        #expect(recorder.events.map(\.logName) == ["revoked", "purchased"])
    }

    @Test func eachStateOfAPurchaseIsSentOnceHoweverOftenItsReported() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let center = makeCenter(marketplace)
        await center.start()
        let coins = Sample.purchase(4, of: Sample.coins)
        let refunded = Sample.purchase(4, of: Sample.coins, revokedAt: Sample.start + 60)

        await marketplace.send(.verified(coins))
        await marketplace.send(.verified(coins))
        await marketplace.send(.verified(refunded))
        await marketplace.send(.verified(refunded))
        await marketplace.send(.verified(Sample.purchase(9)))

        #expect(await eventually { recorder.deliveredIDs.last == 9 })
        #expect(recorder.events.map(\.logName) == ["purchased", "revoked", "purchased"])
        #expect(recorder.revokedIDs == [4])
    }

    @Test func aPartialRefundIsSentWithItsShare() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: clock.closure)
        let center = makeCenter(marketplace)
        await center.start()
        var oneOfThree = Sample.purchase(4, of: Sample.coins, revokedAt: Sample.start + 60)
        oneOfThree.quantity = 3
        oneOfThree.revocationPercentage = Decimal(string: "33.333")

        await marketplace.send(.verified(oneOfThree))

        #expect(await eventually { recorder.revokedIDs == [4] })
        guard case .revoked(let revoked) = recorder.events.first else {
            Issue.record("Expected a revocation, got \(recorder.events)")
            return
        }
        #expect(revoked.quantity == 3)
        #expect(revoked.revocationPercentage == Decimal(string: "33.333"))
    }

    @Test func aPurchaseThatStandsHasNoRevocationShare() {
        let purchase = Sample.purchase(1)

        #expect(purchase.revocationDate == nil)
        #expect(purchase.revocationPercentage == nil)
    }
}
