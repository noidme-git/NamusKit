import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

// The lines the real-world edge cases write: a reversed refund, an outdated report, a plan change that waits for the
// renewal, an offer turned down, a second tap, a device clock that disagrees, a subscription's state changing, a stop
// while a purchase waits its turn, and storefront changes, never with a product, purchase, offer, signature or country
// in the clear.

extension LogCoverageTests {

    @Test func aReversedRefundIsLogged() async {
        let marketplace = makeMarketplace()
        let center = makeCenter(marketplace)
        await center.start()
        let bought = purchase(0)

        await marketplace.send(.verified(bought))
        await marketplace.send(.verified(Sample.purchase(bought.id, of: Self.lifetime, revokedAt: Sample.start + 60)))
        await marketplace.send(.verified(bought))
        let reversed = "The refund of purchase \(token(bought.id)) was reversed"
        #expect(await eventually { sink.entries.contains { $0.message == reversed } })

        expectEntry(.info, "purchases", reversed)
        expectEntry(.debug, "purchases", "Handled purchase \(token(bought.id)): revoked")
        expectNothingPersonal()
    }

    @Test func anOutdatedReportIsLoggedAsSkipped() async {
        let marketplace = makeMarketplace()
        let center = makeCenter(marketplace)
        await center.start()
        let bought = purchase(0)
        var refunded = bought
        refunded.revocationDate = Sample.start + 60
        refunded.signedDate = Sample.start + 60

        await marketplace.send(.verified(bought))
        await marketplace.send(.verified(refunded))
        await marketplace.send(.verified(bought))
        let skipped = "Purchase \(token(bought.id)) was reported before the report handled last: skipped"
        #expect(await eventually { sink.entries.contains { $0.message == skipped } })

        expectEntry(.debug, "purchases", skipped)
        expectNothingPersonal()
    }

    @Test func aPurchaseLeftWaitingItsTurnByAStopIsLogged() async {
        let gate = Gate()
        let marketplace = makeMarketplace()
        let first = purchase(0)
        let center = makeCenter(marketplace) { [gate] _ in await gate.pass() }
        await center.start()
        await marketplace.send(.verified(first))
        #expect(await eventually { await gate.waiterCount == 1 })
        let waiting = purchase(1, of: Self.monthly, expiresAt: Sample.start + 30 * 86_400)
        await marketplace.send(.verified(waiting))
        #expect(await eventually { await center.entitlements.contains(Self.monthly.id) })

        await center.stop()
        await gate.open()
        let left = "Stopped before handling purchase \(token(waiting.id)): it stays unfinished"
        #expect(await eventually { sink.entries.contains { $0.message == left } })

        expectEntry(.notice, "purchases", left)
        expectNothingPersonal()
    }

    @Test func aChangeOfASubscriptionsStateIsLogged() async {
        let current = purchase(0, of: Self.monthly, expiresAt: Sample.start + 86_400)
        let tampered = purchase(1, of: Self.monthly, expiresAt: Sample.start + 86_400)
        let marketplace = makeMarketplace(entitlements: [.verified(current)])
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.setSubscriptions(
            [
                .unverified(GroupSubscription(state: .subscribed, latestPurchase: tampered)),
                .verified(GroupSubscription(state: .inBillingRetry, latestPurchase: current))
            ],
            inGroup: "zebra.group"
        )
        let changed = """
            The subscription of purchase \(token(current.id)) is now inBillingRetry: reading the entitlements again
            """
        #expect(await eventually { sink.entries.contains { $0.message == changed } })

        expectEntry(.debug, "purchases", changed)
        expectEntry(
            .warning,
            "purchases",
            """
            A change of the subscription of purchase \(token(tampered.id)) failed verification: reading the \
            entitlements anyway
            """
        )
        expectNothingPersonal()
    }

    @Test func aScheduledChangeATurnedDownOfferAndASecondTapAreLogged() async {
        let current = purchase(0, of: Self.monthly, expiresAt: Sample.start + 86_400)
        let comeBack = SubscriptionOffer(
            id: "zebra.come.back",
            kind: .winBack,
            displayPrice: "$0.00",
            price: 0,
            period: BillingPeriod(1, .month),
            periodCount: 1,
            paymentMode: .freeTrial
        )
        let yearly = MarketplaceProduct(
            id: "zebra.yearly",
            kind: .autoRenewableSubscription,
            displayName: "Yearly",
            displayPrice: "$19.99",
            price: 19.99,
            currencyCode: "USD",
            subscription: SubscriptionTerms(
                groupID: "zebra.group",
                period: BillingPeriod(1, .year),
                winBackOffers: [comeBack]
            )
        )
        let marketplace = InMemoryMarketplace(
            products: [Self.lifetime, Self.monthly, yearly],
            entitlements: [.verified(current)],
            now: { clock.date }
        )
        let center = makeCenter(marketplace)
        await marketplace.setPurchaseBehavior(.changeAtRenewal)

        #expect(await center.purchase(yearly) == .scheduled(current))
        let signed = PurchaseOptions(offer: .promotional(id: "zebra.loyal", signature: "zebra.signature"))
        #expect(await center.purchase(yearly, options: signed) == .failed(.offerUnavailable))
        await marketplace.setPurchaseBehavior(.complete)
        await marketplace.hold(.purchase)
        let first = Task { await center.purchase(Self.lifetime) }
        #expect(await eventually { await marketplace.heldCallCount(of: .purchase) == 1 })
        #expect(await center.purchase(Self.lifetime) == .failed(.purchaseInProgress))
        await marketplace.release(.purchase)
        _ = await first.value

        let category = "purchases"
        expectEntry(
            .info,
            category,
            "Buying \(token(yearly.id)) changes the subscription when purchase \(token(current.id)) renews"
        )
        expectEntry(.warning, category, "Turned down buying \(token(yearly.id)): an offer it doesn't list")
        expectEntry(.warning, category, "Turned down buying \(token(Self.lifetime.id)): a purchase of it is under way")
        expectNothingPersonal()
    }

    @Test func aPurchaseThatEndsBeforeNowByTheDeviceClockIsAWarning() async {
        let marketplaceClock = ManualClock(startDate: Sample.start)
        let marketplace = InMemoryMarketplace(products: [Self.monthly], now: { marketplaceClock.date })
        clock.advance(by: .seconds(40 * 86_400))
        let center = makeCenter(marketplace)

        guard case .purchased(let bought) = await center.purchase(Self.monthly) else {
            Issue.record("Not bought")
            return
        }

        expectEntry(
            .warning,
            "purchases",
            "Purchase \(token(bought.id)) ends before now by this device's clock: the clock may be wrong"
        )
        expectNothingPersonal()
    }

    @Test func storefrontsAreLoggedWithoutTheirCountry() async {
        let marketplace = makeMarketplace()
        let center = makeCenter(marketplace)
        let home = MarketplaceStorefront(id: "zebra.store.1", countryCode: "ZEB")
        let abroad = MarketplaceStorefront(id: "zebra.store.2", countryCode: "ZZZ")
        await marketplace.setStorefront(home)
        // Dropped at once, so it ends.
        _ = await center.storefrontUpdates()
        #expect(await eventually { sink.entries.contains { $0.message == "A stream of storefronts ended: 0 open" } })

        await center.start()
        #expect(await eventually { await center.storefront == home })
        await marketplace.setStorefront(home)
        await marketplace.setStorefront(abroad)
        #expect(await eventually { await center.storefront == abroad })

        let category = "purchases"
        expectEntry(.debug, category, "Started a stream of storefronts: 1 open")
        expectEntry(.debug, category, "Learned the person's storefront")
        expectEntry(.debug, category, "The marketplace reported the same storefront again: no change")
        expectEntry(.notice, category, "The storefront changed: products and prices need loading again")
        for entry in sink.entries {
            #expect(!entry.message.contains("ZEB") && !entry.message.contains("ZZZ"), "\(entry.message)")
        }
        expectNothingPersonal()
    }
}
