import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// Every operation of the purchase center that asks the marketplace, changes what the person is entitled to, decides
/// what to do with a purchase, or fails writes to the log it's given: at the level docs/KITS.md sets, under
/// "purchases", and never with a product, purchase or subscription group in the clear.
///
/// The tests sell products whose identifiers start with "zebra" and purchases numbered from 7310001, and check that no
/// message shows either. They drive ``PurchaseCenter`` over ``InMemoryMarketplace``, so they sit with the organisms.
/// ``AppStoreMarketplace`` asks StoreKit, which has no stand-in here: its lines are checked in an app with a StoreKit
/// configuration, and here only the paths that fail before StoreKit is asked, a sheet the app didn't supply.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let clock = ManualClock(startDate: Sample.start)
    let recorder = EventRecorder()

    /// The log the center is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }
}

// MARK: - Starting and stopping

extension LogCoverageTests {

    @Test func startingAndStoppingAreLoggedWithWhatTheyFind() async {
        let unfinished = purchase(0)
        let tampered = purchase(1, of: Self.monthly)
        let upgraded = purchase(2, of: Self.monthly, isUpgraded: true)
        let marketplace = makeMarketplace(
            entitlements: [.verified(unfinished), .unverified(tampered)],
            unfinished: [.verified(unfinished), .unverified(tampered), .verified(upgraded)]
        )
        let center = makeCenter(marketplace)

        await center.start()
        await center.start()
        await center.stop()
        await center.stop()

        let category = "purchases"
        expectEntry(.info, category, "Started listening for purchases")
        expectEntry(.debug, category, "Listening for purchases already: the start does nothing")
        expectEntry(.debug, category, "Found 3 unfinished purchases")
        expectEntry(.debug, category, "Handled purchase \(token(unfinished.id)): purchased")
        expectEntry(.info, category, "Finished purchase \(token(unfinished.id))")
        expectEntry(.warning, category, "Left purchase \(token(tampered.id)) unfinished: failed verification")
        expectEntry(.debug, category, "Purchase \(token(upgraded.id)) was upgraded: nothing to handle")
        expectEntry(.info, category, "Finished purchase \(token(upgraded.id))")
        expectEntry(
            .warning,
            category,
            "Left out purchase \(token(tampered.id)) of \(token(Self.monthly.id)): unverified"
        )
        expectEntry(.info, category, "Read the entitlements: 1 verified of 2")
        expectEntry(.info, category, "Stopped listening for purchases")
        expectEntry(.debug, category, "Not listening for purchases: the stop does nothing")
        expectNothingPersonal()
    }

    @Test func aStopWhileTheStartWaitsIsLogged() async {
        let marketplace = makeMarketplace()
        let center = makeCenter(marketplace)
        await marketplace.hold(.updates)
        let starting = Task { await center.start() }
        #expect(await eventually { await marketplace.heldCallCount(of: .updates) == 1 })

        await center.stop()
        await marketplace.release(.updates)
        await starting.value

        expectEntry(.info, "purchases", "Stopped before listening for purchases")
        expectEntry(.debug, "purchases", "Stopped while the start waited for the marketplace: not listening")
        #expect(sink.entries.contains { $0.message == "Stopped listening for purchases" } == false)
        expectNothingPersonal()
    }
}

// MARK: - Products

extension LogCoverageTests {

    @Test func loadingProductsLogsWhatWasFoundAndWhatFailed() async throws {
        let marketplace = makeMarketplace()
        let center = makeCenter(marketplace)

        _ = try await center.products(for: [])
        _ = try await center.products(for: [Self.lifetime.id, Self.monthly.id])
        _ = try await center.products(for: [Self.lifetime.id, "zebra.unknown"])
        await marketplace.setError(.networkUnavailable, for: .products)
        await #expect(throws: PurchaseError.networkUnavailable) { try await center.products(for: [Self.lifetime.id]) }
        await marketplace.setCanMakePayments(false)
        #expect(await center.canMakePayments == false)

        let category = "purchases"
        expectEntry(.debug, category, "Asked for no products: none loaded")
        expectEntry(.info, category, "Loaded 2 products")
        expectEntry(.notice, category, "Found 1 of 2 products: the rest aren't sold here")
        expectEntry(.error, category, "Couldn't load 1 products: PurchaseError.networkUnavailable")
        expectEntry(.debug, category, "Payments allowed on this device: false")
        expectNothingPersonal()
    }
}

// MARK: - Buying

extension LogCoverageTests {

    @Test func eachWayAPurchaseEndsIsLoggedAtItsLevel() async {
        let marketplace = makeMarketplace(entitlements: [.verified(purchase(0))])
        let center = makeCenter(marketplace)
        let product = token(Self.lifetime.id)

        _ = await center.purchase(Self.lifetime, options: PurchaseOptions(quantity: 0))
        await marketplace.setPurchaseBehavior(.cancel)
        _ = await center.purchase(Self.lifetime)
        await marketplace.setError(.cancelled, for: .purchase)
        _ = await center.purchase(Self.lifetime)
        await marketplace.setError(nil, for: .purchase)
        await marketplace.setPurchaseBehavior(.pending)
        _ = await center.purchase(Self.lifetime)
        await marketplace.setPurchaseBehavior(.completeUnverified)
        _ = await center.purchase(Self.lifetime)
        await marketplace.setPurchaseBehavior(.complete)
        let outcome = await center.purchase(Self.lifetime)
        await marketplace.setCanMakePayments(false)
        _ = await center.purchase(Self.lifetime)

        guard case .purchased(let bought) = outcome else {
            Issue.record("Not bought: \(outcome)")
            return
        }
        let category = "purchases"
        expectEntry(.warning, category, "Turned down buying \(product): a quantity of less than one")
        expectEntry(.info, category, "Asked to buy \(product)")
        expectEntry(.info, category, "Buying \(product) was cancelled")
        expectEntry(.info, category, "Purchase of \(product) is waiting for approval")
        expectEntry(.error, category, "Purchase \(token(Self.firstID + 1)) of \(product) failed verification")
        expectEntry(.info, category, "Bought \(product) as purchase \(token(bought.id))")
        expectEntry(.info, category, "Finished purchase \(token(bought.id))")
        expectEntry(.debug, category, "The entitlements changed: 1 products")
        expectEntry(.warning, category, "Couldn't buy \(product): PurchaseError.paymentsNotAllowed")
        #expect(sink.entries.filter { $0.message == "Buying \(product) was cancelled" }.count == 2)
        expectNothingPersonal()
    }

    @Test func aPurchaseTheAppCouldNotHandleIsAnError() async {
        let marketplace = makeMarketplace()
        recorder.setFailing(true)
        let center = makeCenter(marketplace)

        guard case .purchased(let bought) = await center.purchase(Self.lifetime) else {
            Issue.record("Not bought")
            return
        }

        expectEntry(.error, "purchases", "Couldn't handle purchase \(token(bought.id)), left unfinished")
        expectNothingPersonal()
    }

    @Test func aSecondReportOfAPurchaseWaitsThenSkipsIt() async throws {
        let marketplace = makeMarketplace(entitlements: [.verified(purchase(0))])
        let gate = Gate()
        let center = makeCenter(marketplace) { _ in await gate.pass() }
        await center.start()

        let buying = Task { await center.purchase(Self.lifetime) }
        #expect(await eventually { await gate.waiterCount == 1 })
        let unfinished = try #require(await marketplace.unfinishedPurchases().first)
        await marketplace.send(unfinished)
        let id = token(unfinished.unsafeValue.id)
        #expect(await eventually {
            sink.entries.contains { $0.message == "Purchase \(id) is being handled already: waiting for that" }
        })
        await gate.open()
        _ = await buying.value
        #expect(await eventually {
            sink.entries.contains { $0.message == "Purchase \(id) was handled already: skipped" }
        })

        expectEntry(.info, "purchases", "Purchase \(id) of \(token(Self.lifetime.id)) arrived")
        expectNothingPersonal()
    }

    @Test func aPurchaseThatArrivesIsLoggedVerifiedOrNot() async {
        let marketplace = makeMarketplace()
        let center = makeCenter(marketplace)
        await center.start()
        let arrived = purchase(0)
        let tampered = purchase(1)

        await marketplace.send(.verified(arrived))
        await marketplace.send(.unverified(tampered))
        let ignored = "Ignored purchase \(token(tampered.id)) of \(token(Self.lifetime.id)): unverified"
        #expect(await eventually { sink.entries.contains { $0.message == ignored } })

        expectEntry(.info, "purchases", "Purchase \(token(arrived.id)) of \(token(Self.lifetime.id)) arrived")
        expectEntry(.warning, "purchases", ignored)
        expectNothingPersonal()
    }
}

// MARK: - Entitlements

extension LogCoverageTests {

    @Test func readingTheEntitlementsIsLoggedWithItsStreamsAndItsWatch() async {
        let ending = purchase(0, of: Self.monthly, expiresAt: Sample.start + 3_600)
        let marketplace = makeMarketplace(entitlements: [.verified(ending)])
        let center = makeCenter(marketplace)
        // Dropped at once, so it ends.
        _ = await center.entitlementUpdates()
        #expect(await eventually { sink.entries.contains { $0.message == "A stream of entitlements ended: 0 open" } })
        await center.start()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3_600))
        let reread = "A subscription period ended: reading the entitlements again"
        #expect(await eventually { sink.entries.contains { $0.message == "The entitlements changed: 0 products" } })

        let category = "purchases"
        expectEntry(.debug, category, "Started a stream of entitlements: 1 open")
        expectEntry(.debug, category, "The entitlements changed: 1 products")
        expectEntry(.debug, category, "Watching for the next subscription period to end")
        expectEntry(.debug, category, reread)
        expectEntry(.debug, category, "The entitlements changed: 0 products")
        expectNothingPersonal()
    }

    @Test func aReadThatANewerOneOvertookIsDropped() async {
        let marketplace = makeMarketplace(entitlements: [.verified(purchase(0))])
        let center = makeCenter(marketplace)
        await marketplace.hold(.entitlements)
        let slow = Task { await center.refreshEntitlements() }
        #expect(await eventually { await marketplace.heldCallCount(of: .entitlements) == 1 })

        await center.refreshEntitlements()
        await marketplace.release(.entitlements)
        await slow.value

        expectEntry(.info, "purchases", "Read the entitlements: 1 verified of 1")
        expectEntry(.debug, "purchases", "A newer read of the entitlements came first: this one is dropped")
        expectNothingPersonal()
    }
}

// MARK: - Subscriptions, restoring, refunds and offer codes

extension LogCoverageTests {

    @Test func theRequestsPassedOnAreLoggedWithHowTheyEnded() async throws {
        let marketplace = makeMarketplace()
        let center = makeCenter(marketplace)
        let group = "zebra.group"
        let tampered = GroupSubscription(state: .subscribed, latestPurchase: purchase(0, of: Self.monthly))
        let real = GroupSubscription(state: .inBillingRetry, latestPurchase: purchase(1, of: Self.monthly))
        await marketplace.setSubscriptions([.unverified(tampered), .verified(real)], inGroup: group)

        _ = try await center.subscription(inGroup: group)
        _ = try await center.subscription(inGroup: "zebra.empty")
        await marketplace.setError(.marketplaceUnavailable, for: .subscriptions)
        await #expect(throws: PurchaseError.marketplaceUnavailable) { try await center.subscription(inGroup: group) }

        try await center.restore()
        await marketplace.setError(.cancelled, for: .sync)
        await #expect(throws: PurchaseError.cancelled) { try await center.restore() }

        let refunded = purchase(2)
        _ = try await center.requestRefund(for: refunded)
        await marketplace.setError(.refundAlreadyRequested, for: .refund)
        await #expect(throws: PurchaseError.refundAlreadyRequested) { try await center.requestRefund(for: refunded) }

        try await center.redeemOfferCode()
        await marketplace.setError(.unsupported, for: .offerCode)
        await #expect(throws: PurchaseError.unsupported) { try await center.redeemOfferCode() }

        let category = "purchases"
        let groupToken = token(group)
        expectEntry(.warning, category, "Left out a subscription in group \(groupToken): failed verification")
        expectEntry(.debug, category, "Read 2 subscriptions in group \(groupToken): the best is inBillingRetry")
        expectEntry(.debug, category, "Read 0 subscriptions in group \(token("zebra.empty")): none verified")
        expectEntry(
            .error,
            category,
            "Couldn't read the subscriptions in group \(groupToken): PurchaseError.marketplaceUnavailable"
        )
        expectEntry(.info, category, "Asked to restore purchases")
        expectEntry(.info, category, "Restored purchases")
        expectEntry(.info, category, "Couldn't restore purchases: PurchaseError.cancelled")
        let refund = token(refunded.id)
        expectEntry(.info, category, "Asked to request a refund for purchase \(refund)")
        expectEntry(.info, category, "The refund request for purchase \(refund) ended: submitted")
        expectEntry(
            .warning,
            category,
            "Couldn't request a refund for purchase \(refund): PurchaseError.refundAlreadyRequested"
        )
        expectEntry(.info, category, "Asked to redeem an offer code")
        expectEntry(.debug, category, "The offer code sheet closed")
        expectEntry(.error, category, "Couldn't show the offer code sheet: PurchaseError.unsupported")
        expectNothingPersonal()
    }
}

// MARK: - The App Store

extension LogCoverageTests {

    @Test func aSheetTheAppDidNotSupplyIsDetailUnderTheAppStoreAndAFailureOfTheCenter() async {
        let center = PurchaseCenter(marketplace: AppStoreMarketplace(log: log), log: log)
        let refunded = purchase(0)

        await #expect(throws: PurchaseError.unsupported) { try await center.requestRefund(for: refunded) }
        await #expect(throws: PurchaseError.unsupported) { try await center.redeemOfferCode() }

        let appStore = "purchases.app-store"
        expectEntry(.debug, appStore, "Can't show the refund sheet: the app supplied none")
        expectEntry(.debug, appStore, "Can't show the offer code sheet: the app supplied none")
        expectEntry(
            .error,
            "purchases",
            "Couldn't request a refund for purchase \(token(refunded.id)): PurchaseError.unsupported"
        )
        expectEntry(.error, "purchases", "Couldn't show the offer code sheet: PurchaseError.unsupported")
        // Each failure is counted once, by the center that was asked.
        #expect(sink.entries.filter { $0.level >= .warning }.count == 2)
        #expect(sink.entries.filter { $0.category == appStore }.allSatisfy { $0.level == .debug })
        expectNothingPersonal()
    }
}

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitPurchases")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /purchases(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "PurchaseCenter": "purchases",
        "AppStoreMarketplace": "purchases.app-store"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "InMemoryMarketplace": """
            A stand-in for tests and previews that does what the test sets: the purchase center logs what it asks of \
            it, as of any marketplace.
            """,
        "Marketplace": "A protocol: the seam a purchase center logs its requests through.",
        "Verification": "A value: whether a signature verified, which the center logs as it acts on it.",
        "PurchaseError": "A value: the error this kit throws, which the center logs by its case at its own level.",
        "PurchaseEvent": "A value: what the center hands the app, which it logs by its kind.",
        "PurchaseOutcome": "A value: how a purchase ended, which the center logs as it returns it.",
        "PurchaseResponse": "A value: how the marketplace answered, which the center logs as it acts on it.",
        "RefundRequestOutcome": "A value: how a refund request ended, which the center logs by its name.",
        "ProductKind": "A value.",
        "BillingPeriod": "A value.",
        "Entitlements": "A value: what the person holds, which the center logs by its count.",
        "GroupSubscription": "A value: the center logs its state, never its purchase.",
        "SubscriptionOffer": "A value whose identifier and prices are the app's: the center logs none of them.",
        "MarketplaceProduct": "A value whose names and prices are the app's: the center logs its identifier, redacted.",
        "Purchase": "A value: the center logs its identifier and product, redacted.",
        "PurchaseOptions": "A value whose account token, quantity and offer, with its signature, stay out of logs.",
        "SubscriptionTerms": "A value.",
        "MarketplaceStorefront": "A value: the person's country, which the center never logs."
    ]
}
