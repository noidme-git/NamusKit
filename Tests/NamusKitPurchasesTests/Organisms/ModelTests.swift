import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

@Suite("Entitlements")
struct EntitlementsTests {
    let now = Sample.start

    @Test func onePurchasePerProductIsKeptOrderedByProduct() {
        let entitlements = Entitlements(purchases: [
            Sample.purchase(3, of: Sample.monthly, expiresAt: now + 100),
            Sample.purchase(1)
        ])

        #expect(entitlements.purchases.map(\.productID) == [Sample.lifetime.id, Sample.monthly.id])
        #expect(entitlements.productIDs == [Sample.lifetime.id, Sample.monthly.id])
        #expect(entitlements.contains(Sample.monthly.id))
        #expect(!entitlements.contains(Sample.yearly.id))
        #expect(entitlements.purchase(for: Sample.monthly.id)?.id == 3)
        #expect(entitlements.purchase(for: Sample.yearly.id) == nil)
    }

    @Test func thePurchaseThatLastsLongestIsKept() {
        let sooner = Sample.purchase(1, of: Sample.monthly, expiresAt: now + 100)
        let later = Sample.purchase(2, of: Sample.monthly, expiresAt: now + 200)

        #expect(Entitlements(purchases: [later, sooner]).purchase(for: Sample.monthly.id) == later)
        #expect(Entitlements(purchases: [sooner, later]).purchase(for: Sample.monthly.id) == later)
    }

    @Test func aPurchaseThatNeverExpiresOutlastsOneThatDoes() {
        let expiring = Sample.purchase(1, expiresAt: now + 1_000)
        let lasting = Sample.purchase(2)

        #expect(Entitlements(purchases: [expiring, lasting]).purchase(for: Sample.lifetime.id) == lasting)
        #expect(Entitlements(purchases: [lasting, expiring]).purchase(for: Sample.lifetime.id) == lasting)
    }

    @Test func betweenEqualEndsTheLaterPurchaseIsKept() {
        let earlier = Sample.purchase(1, purchasedAt: now)
        let later = Sample.purchase(2, purchasedAt: now + 1)

        #expect(Entitlements(purchases: [later, earlier]).purchase(for: Sample.lifetime.id) == later)
    }

    @Test func emptyIsEmpty() {
        #expect(Entitlements.empty.isEmpty)
        #expect(Entitlements.empty.productIDs.isEmpty)
        #expect(!Entitlements(purchases: [Sample.purchase(1)]).isEmpty)
    }

    @Test func purchasesThatNeverGrantAreLeftOut() {
        let entitlements = Entitlements(purchases: [
            Sample.purchase(1, of: Sample.coins),
            Sample.purchase(2, revokedAt: now - 1),
            Sample.purchase(3, of: Sample.monthly, expiresAt: now + 1, isUpgraded: true),
            Sample.purchase(4, of: Sample.yearly, expiresAt: now - 1)
        ])

        // An expiration date is taken as it is: the marketplace reported the yearly subscription, as in a grace period.
        #expect(entitlements.productIDs == [Sample.yearly.id])
    }

    @Test func nonRenewingPurchasesAreKeptApartAndStacked() {
        let earlier = Sample.purchase(5, of: Sample.seasonPass, purchasedAt: now - 86_400)
        let later = Sample.purchase(2, of: Sample.seasonPass, purchasedAt: now)
        let refunded = Sample.purchase(7, of: Sample.seasonPass, purchasedAt: now, revokedAt: now)
        let entitlements = Entitlements(purchases: [later, Sample.purchase(1), refunded, earlier, later])

        #expect(entitlements.nonRenewingPurchases == [earlier, later])
        #expect(!entitlements.contains(Sample.seasonPass.id))
        #expect(entitlements.productIDs == [Sample.lifetime.id])
        #expect(!Entitlements(purchases: [earlier]).isEmpty)
    }

    @Test func onlySubscriptionsRunningAtTheReadExpireByTheClock() {
        let readDate = now
        let entitlements = Entitlements(purchases: [
            Sample.purchase(1),
            Sample.purchase(2, of: Sample.monthly, expiresAt: now + 60),
            Sample.purchase(3, of: Sample.yearly, expiresAt: now - 60),
            Sample.purchase(4, of: Sample.seasonPass)
        ])

        let soon = entitlements.removingExpired(readAt: readDate, at: now + 59)
        let later = entitlements.removingExpired(readAt: readDate, at: now + 60)

        #expect(soon.productIDs == [Sample.lifetime.id, Sample.monthly.id, Sample.yearly.id])
        #expect(later.productIDs == [Sample.lifetime.id, Sample.yearly.id])
        #expect(later.nonRenewingPurchases.map(\.id) == [4])
        #expect(entitlements.nextExpiration(after: readDate) == now + 60)
        #expect(entitlements.nextExpiration(after: now + 60) == nil)
    }
}

@Suite("Purchase")
struct PurchaseTests {
    @Test func theOriginalIDIsTheOwnIDUnlessGiven() {
        let first = Purchase(id: 5, productID: "a", productKind: .nonConsumable, purchaseDate: Sample.start)
        let renewal = Purchase(
            id: 9,
            originalID: 5,
            productID: "a",
            productKind: .nonConsumable,
            purchaseDate: Sample.start
        )

        #expect(first.originalID == 5)
        #expect(renewal.originalID == 5)
    }

    @Test func aNewPurchaseIsOwnedAndInProduction() {
        let purchase = Purchase(id: 1, productID: "a", productKind: .consumable, purchaseDate: Sample.start)

        #expect(purchase.ownership == .purchased)
        #expect(purchase.environment == .production)
        #expect(purchase.quantity == 1)
        #expect(purchase.offer == nil)
    }
}

@Suite("Subscription")
struct SubscriptionTests {
    func subscription(_ state: GroupSubscription.State, expiresAt expiry: Date) -> GroupSubscription {
        GroupSubscription(state: state, latestPurchase: Sample.purchase(1, of: Sample.monthly, expiresAt: expiry))
    }

    @Test(arguments: GroupSubscription.State.allCases)
    func onlySubscribedAndGracePeriodAreActive(state: GroupSubscription.State) {
        let isActive = subscription(state, expiresAt: Sample.start).isActive

        #expect(isActive == (state == .subscribed || state == .inGracePeriod))
    }

    @Test func moreAccessRanksAboveALaterEnd() {
        let subscribed = subscription(.subscribed, expiresAt: Sample.start)
        let retrying = subscription(.inBillingRetry, expiresAt: Sample.start + 1_000)

        #expect(subscribed.ranksAbove(retrying))
        #expect(!retrying.ranksAbove(subscribed))
    }

    @Test func theStatesRankByAccess() {
        let order: [GroupSubscription.State] = [.subscribed, .inGracePeriod, .inBillingRetry, .expired, .revoked]

        #expect(order.map { subscription($0, expiresAt: Sample.start).accessRank } == [0, 1, 2, 3, 4])
    }

    @Test func renewalDetailsDefaultToNothingPending() {
        let renewal = GroupSubscription.Renewal(willAutoRenew: true)

        #expect(renewal.nextProductID == nil)
        #expect(renewal.expirationReason == nil)
        #expect(!renewal.isInBillingRetry)
        #expect(renewal.gracePeriodExpirationDate == nil)
    }
}

@Suite("Verification")
struct VerificationTests {
    @Test func onlyAVerifiedValueIsGiven() {
        let purchase = Sample.purchase(1)

        #expect(Verification.verified(purchase).verifiedValue == purchase)
        #expect(Verification.unverified(purchase).verifiedValue == nil)
        #expect(Verification.unverified(purchase).unsafeValue == purchase)
    }
}

@Suite("Errors and logs", .timeLimit(.minutes(1)))
struct ErrorAndLogTests {
    @Test(arguments: [
        (PurchaseError.networkUnavailable, true),
        (.marketplaceUnavailable, true),
        (.unsupported, false),
        (.cancelled, false),
        (.verificationFailed, false),
        (.paymentsNotAllowed, false),
        (.unexpected(domain: "SKErrorDomain", code: 2), false)
    ])
    func onlyReachabilityFailuresAreRetryable(error: PurchaseError, isRetryable: Bool) {
        #expect(error.isRetryable == isRetryable)
    }

    @Test func anUnexpectedErrorLogsItsDomainAndCode() {
        #expect(PurchaseError.unexpected(domain: "SKErrorDomain", code: 2).logDescription
            == "PurchaseError.unexpected SKErrorDomain 2")
        #expect(PurchaseError.offerUnavailable.logDescription == "PurchaseError.offerUnavailable")
    }

    @Test func logsRedactPurchaseIdentifiers() async {
        let sink = InMemoryLogSink()
        let redactor = Redactor(salt: Data(repeating: 7, count: 16))
        let log = Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor)
        let marketplace = InMemoryMarketplace()
        let center = PurchaseCenter(marketplace: marketplace, log: log)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(987_654_321)))

        #expect(await eventually { await center.entitlements.contains(Sample.lifetime.id) })
        let entries = sink.entries
        #expect(entries.allSatisfy { $0.category == "purchases" })
        #expect(entries.contains { $0.message.contains("<id:") })
        #expect(!entries.contains { $0.message.contains("987654321") })
    }

    @Test func aPurchaseThatFailsVerificationIsLoggedAsAnError() async {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink)
        let marketplace = InMemoryMarketplace(products: [Sample.lifetime])
        await marketplace.setPurchaseBehavior(.completeUnverified)
        let center = PurchaseCenter(marketplace: marketplace, log: log)

        _ = await center.purchase(Sample.lifetime)

        #expect(sink.entries.contains { $0.level == .error && $0.message.contains("failed verification") })
    }
}

@Suite("In-memory marketplace", .timeLimit(.minutes(1)))
struct InMemoryMarketplaceTests {
    @Test func purchasesAreNumberedAfterTheHighestGiven() async throws {
        let marketplace = InMemoryMarketplace(
            products: Sample.all,
            entitlements: [.verified(Sample.purchase(7))],
            unfinished: [.verified(Sample.purchase(12, of: Sample.coins))]
        )

        let response = try await marketplace.purchase(Sample.coins.id, options: PurchaseOptions())

        #expect(response == .completed(.verified(Purchase(
            id: 13,
            productID: Sample.coins.id,
            productKind: .consumable,
            purchaseDate: response.purchaseDate ?? .distantPast
        ))))
    }

    @Test func aSubscriptionRunsForItsPeriodFromTheClock() async throws {
        let clock = ManualClock(startDate: Sample.start)
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })

        let response = try await marketplace.purchase(Sample.monthly.id, options: PurchaseOptions())

        guard case .completed(.verified(let purchase)) = response else {
            Issue.record("Expected a verified purchase, got \(response)")
            return
        }
        #expect(purchase.purchaseDate == Sample.start)
        #expect(purchase.expirationDate == BillingPeriod(1, .month).end(from: Sample.start))
        #expect(purchase.subscriptionGroupID == "pro")
    }

    @Test func aConsumableIsNeverACurrentEntitlement() async throws {
        let marketplace = InMemoryMarketplace(products: Sample.all)

        _ = try await marketplace.purchase(Sample.coins.id, options: PurchaseOptions())

        #expect(await marketplace.currentEntitlements().isEmpty)
        #expect(await marketplace.unfinishedPurchases().count == 1)
    }

    @Test func anUnfinishedPurchaseOfAProductThatLastsIsACurrentEntitlement() async {
        let left = Sample.purchase(6)
        let coins = Sample.purchase(7, of: Sample.coins)
        let marketplace = InMemoryMarketplace(unfinished: [.verified(left), .verified(coins)])

        #expect(await marketplace.currentEntitlements() == [.verified(left)])
    }

    @Test func theEntitlementsGivenAreReportedWhateverTheUnfinishedPurchasesSay() async {
        let current = Sample.purchase(1)
        let marketplace = InMemoryMarketplace(
            entitlements: [.verified(current)],
            unfinished: [.verified(Sample.purchase(2))]
        )

        #expect(await marketplace.currentEntitlements() == [.verified(current)])
    }

    @Test func aRevokedPurchaseEndsTheEntitlement() async {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))])

        await marketplace.send(.verified(Sample.purchase(1, revokedAt: Sample.start)))

        #expect(await marketplace.currentEntitlements().isEmpty)
    }

    @Test func aLaterPurchaseReplacesTheProductsEntitlement() async {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))])

        await marketplace.send(.verified(Sample.purchase(2)))

        #expect(await marketplace.currentEntitlements() == [.verified(Sample.purchase(2))])
    }

    @Test func finishingStopsReportingAPurchaseAsUnfinished() async {
        let left = Sample.purchase(3, of: Sample.coins)
        let marketplace = InMemoryMarketplace(unfinished: [.verified(left)])

        await marketplace.finish(left)

        #expect(await marketplace.unfinishedPurchases().isEmpty)
        #expect(await marketplace.finishedPurchaseIDs == [3])
    }

    @Test func aFailureLastsUntilCleared() async throws {
        let marketplace = InMemoryMarketplace()
        await marketplace.setError(.networkUnavailable, for: .sync)

        await #expect(throws: PurchaseError.networkUnavailable) { try await marketplace.sync() }
        await #expect(throws: PurchaseError.networkUnavailable) { try await marketplace.sync() }

        await marketplace.setError(nil, for: .sync)
        try await marketplace.sync()
        #expect(await marketplace.syncCount == 3)
    }

    @Test func anExpiredSubscriptionLeavesUnlessInAGracePeriod() async {
        let clock = ManualClock(startDate: Sample.start)
        let monthly = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start + 60)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(monthly)], now: { clock.date })
        #expect(await marketplace.currentEntitlements() == [.verified(monthly)])

        clock.advance(by: .seconds(60))
        #expect(await marketplace.currentEntitlements().isEmpty)

        await marketplace.setInGracePeriod(true, productID: Sample.monthly.id)
        #expect(await marketplace.currentEntitlements() == [.verified(monthly)])
    }

    @Test func everyNonRenewingPurchaseIsACurrentEntitlement() async {
        let first = Sample.purchase(1, of: Sample.seasonPass)
        let second = Sample.purchase(2, of: Sample.seasonPass)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(first)])

        await marketplace.send(.verified(second))
        #expect(await marketplace.currentEntitlements() == [.verified(first), .verified(second)])

        await marketplace.send(.verified(Sample.purchase(1, of: Sample.seasonPass, revokedAt: Sample.start)))
        #expect(await marketplace.currentEntitlements() == [.verified(second)])
    }

    @Test func aHeldCallReturnsItsAnswerWhenReleased() async {
        let marketplace = InMemoryMarketplace(entitlements: [.verified(Sample.purchase(1))])
        await marketplace.hold(.entitlements)

        let held = Task { await marketplace.currentEntitlements() }
        #expect(await eventually { await marketplace.heldCallCount(of: .entitlements) == 1 })
        await marketplace.send(.verified(Sample.purchase(1, revokedAt: Sample.start)))
        #expect(await marketplace.currentEntitlements().isEmpty)

        await marketplace.release(.entitlements)
        #expect(await held.value == [.verified(Sample.purchase(1))])
        #expect(await marketplace.heldCallCount(of: .entitlements) == 0)
    }

    @Test(arguments: [(1, BillingPeriod.Unit.week, 7.0), (3, .day, 3.0), (1, .year, 365.0)])
    func periodsEndOnTheCalendar(value: Int, unit: BillingPeriod.Unit, days: Double) {
        let end = BillingPeriod(value, unit).end(from: Date(timeIntervalSince1970: 0))

        #expect(end == Date(timeIntervalSince1970: days * 86_400))
    }
}

extension PurchaseResponse {
    /// The date of a completed purchase, for building the purchase a test expects.
    fileprivate var purchaseDate: Date? {
        if case .completed(let verification) = self { verification.unsafeValue.purchaseDate } else { nil }
    }
}
