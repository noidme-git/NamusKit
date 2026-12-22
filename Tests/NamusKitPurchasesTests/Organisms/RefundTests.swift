import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// Refunds and revocations as the App Store sends them: a refund of the whole purchase or a share of it, and a refund
/// the App Store reverses later, each report signed after the one before.
@Suite("Refunds and revocations")
struct RefundTests {
    let clock = ManualClock(startDate: Sample.start)
    let recorder = EventRecorder()

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: recorder.closure)
    }

    @Test func aReversedRefundGivesThePurchaseBack() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        let refund = Sample.purchase(4, of: Sample.coins, signedAt: Sample.start + 60, revokedAt: Sample.start + 60)

        await marketplace.send(.verified(Sample.purchase(4, of: Sample.coins)))
        #expect(await eventually { recorder.deliveredIDs == [4] })
        await marketplace.send(.verified(refund))
        #expect(await eventually { recorder.revokedIDs == [4] })
        await marketplace.send(.verified(Sample.purchase(4, of: Sample.coins, signedAt: Sample.start + 120)))

        #expect(await eventually { recorder.deliveredIDs == [4, 4] })
        #expect(recorder.events.map(\.logName) == ["purchased", "revoked", "purchased"])
    }

    @Test func anEarlierCopyOfAPurchaseNeverUndoesItsRefund() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        let coins = Sample.purchase(4, of: Sample.coins)
        let refund = Sample.purchase(4, of: Sample.coins, signedAt: Sample.start + 60, revokedAt: Sample.start + 60)

        await marketplace.send(.verified(coins))
        await marketplace.send(.verified(refund))
        // The copy signed before the refund, as one the kit still held while the refund went through.
        await marketplace.send(.verified(coins))
        await marketplace.send(.verified(Sample.purchase(9)))

        #expect(await eventually { recorder.deliveredIDs.last == 9 })
        #expect(recorder.deliveredIDs == [4, 9])
        #expect(recorder.revokedIDs == [4])
    }

    @Test func aLargerShareRefundedLaterIsSentAsAnotherRevocation() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        let refundedAt = Sample.start + 60
        var oneOfThree = Sample.purchase(4, of: Sample.coins, signedAt: refundedAt, revokedAt: refundedAt)
        oneOfThree.quantity = 3
        oneOfThree.revocationPercentage = Decimal(string: "33.333")
        var twoOfThree = oneOfThree
        twoOfThree.signedDate = Sample.start + 120
        twoOfThree.revocationPercentage = Decimal(string: "66.667")

        await marketplace.send(.verified(oneOfThree))
        await marketplace.send(.verified(twoOfThree))
        await marketplace.send(.verified(twoOfThree))

        #expect(await eventually { recorder.revokedIDs == [4, 4] })
        await marketplace.send(.verified(Sample.purchase(9)))
        #expect(await eventually { recorder.deliveredIDs == [9] })
        #expect(recorder.events.compactMap { event in
            if case .revoked(let purchase) = event { purchase.revocationPercentage } else { nil }
        } == [Decimal(string: "33.333"), Decimal(string: "66.667")])
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefundWaitsForItsPurchaseToBeHandled() async {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let gate = Gate()
        let recorder = recorder
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        // Only the purchase waits at the gate: a refund handled before it is recorded first.
        let center = PurchaseCenter(marketplace: marketplace, log: log, clock: clock, now: { clock.date }) { event in
            if case .purchased = event {
                await gate.pass()
            }
            try await recorder.closure(event)
        }
        await center.start()
        let buying = Task { await center.purchase(Sample.coins) }
        #expect(await eventually { await gate.waiterCount == 1 })
        guard let bought = await marketplace.unfinishedPurchases().first?.verifiedValue else {
            Issue.record("Expected the purchase unfinished while it's handled")
            return
        }

        var refunded = bought
        refunded.revocationDate = clock.date
        refunded.signedDate = clock.date + 60
        await marketplace.send(.verified(refunded))
        #expect(await eventually {
            sink.entries.contains { $0.message.hasSuffix("is being handled already: waiting for that") }
        })
        await gate.open()
        _ = await buying.value

        #expect(await eventually { recorder.events.count == 2 })
        #expect(recorder.events == [.purchased(bought), .revoked(refunded)])
        #expect(await eventually { await marketplace.finishedPurchaseIDs == [bought.id, bought.id] })
    }

    @Test func aReversedRefundOfAProductThatLastsEntitlesAgain() async {
        let owned = Sample.purchase(1)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(owned)], now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(1, revokedAt: Sample.start + 60)))
        #expect(await eventually { await center.entitlements.isEmpty })
        await marketplace.send(.verified(owned))

        #expect(await eventually { await marketplace.finishedPurchaseIDs == [1, 1] })
        #expect(await center.entitlements.contains(Sample.lifetime.id))
        #expect(recorder.events.map(\.logName) == ["revoked", "purchased"])
    }

    @Test func eachStateOfAPurchaseIsSentOnceHoweverOftenItsReported() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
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
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        var oneOfThree = Sample.purchase(4, of: Sample.coins, revokedAt: Sample.start + 60)
        oneOfThree.quantity = 3
        oneOfThree.revocationPercentage = Decimal(string: "33.333")

        await marketplace.send(.verified(oneOfThree))

        #expect(await eventually { recorder.revokedIDs == [4] })
        #expect(recorder.deliveredIDs.isEmpty)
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
