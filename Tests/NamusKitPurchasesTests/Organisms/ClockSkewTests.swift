import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// A device clock that disagrees with the marketplace's. The marketplace decides what's current at each read, and
/// the device clock only ends a subscription it reported as running when that period ends: so a clock set ahead
/// doesn't cut off a subscription the marketplace still reports, and a clock set back never extends one past the next
/// read.
@Suite("Clock skew", .timeLimit(.minutes(1)))
struct ClockSkewTests {
    let marketplaceClock = ManualClock(startDate: Sample.start)
    let periodEnd = Sample.start + 30 * 86_400

    @Test func aSubscriptionTheMarketplaceReportsStaysWhenTheDeviceClockIsAhead() async {
        let deviceClock = ManualClock(startDate: Sample.start + 40 * 86_400)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: periodEnd)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { marketplaceClock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: deviceClock, now: { deviceClock.date })

        await center.start()

        #expect(await center.entitlements.contains(Sample.monthly.id))
    }

    @Test func aDeviceClockSetBackNeverExtendsASubscriptionPastTheNextRead() async {
        let deviceClock = ManualClock(startDate: Sample.start - 10 * 86_400)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: periodEnd)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { marketplaceClock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: deviceClock, now: { deviceClock.date })
        // Read without starting, so no watch for the period's end reads again by itself while the test looks.
        await center.refreshEntitlements()
        #expect(await center.entitlements.contains(Sample.monthly.id))

        marketplaceClock.advance(by: .seconds(40 * 86_400))
        await center.refreshEntitlements()

        // The device clock still says the period runs, but the marketplace no longer reports it.
        #expect(deviceClock.date < periodEnd)
        #expect(await center.entitlements.isEmpty)
    }

    @Test func aPurchaseThatEndsBeforeNowByTheDeviceClockStillGrantsAndIsLogged() async {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let deviceClock = ManualClock(startDate: Sample.start + 40 * 86_400)
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { marketplaceClock.date })
        let center = PurchaseCenter(marketplace: marketplace, log: log, clock: deviceClock, now: { deviceClock.date })

        let outcome = await center.purchase(Sample.monthly)

        guard case .purchased = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(await center.entitlements.contains(Sample.monthly.id))
        #expect(sink.entries.contains { entry in
            entry.level == .warning && entry.category == "purchases"
                && entry.message.contains("ends before now by this device's clock")
        })
    }

    @Test func aDeviceClockThatMovesAheadAfterTheReadEndsTheSubscriptionUntilTheNextRead() async {
        let deviceClock = ManualClock(startDate: Sample.start)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: periodEnd)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { marketplaceClock.date })
        let center = PurchaseCenter(marketplace: marketplace, clock: deviceClock, now: { deviceClock.date })
        // Read without starting, so no watch for the period's end reads again by itself while the test looks.
        await center.refreshEntitlements()
        #expect(await center.entitlements.contains(Sample.monthly.id))

        deviceClock.advance(by: .seconds(40 * 86_400))
        #expect(await center.entitlements.isEmpty)
        await center.refreshEntitlements()

        #expect(await center.entitlements.contains(Sample.monthly.id))
    }
}
