import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

// MARK: - What the tests sell

extension LogCoverageTests {
    static let lifetime = MarketplaceProduct(
        id: "zebra.lifetime",
        kind: .nonConsumable,
        displayName: "Lifetime",
        displayPrice: "$9.99",
        price: 9.99,
        currencyCode: "USD"
    )

    static let monthly = MarketplaceProduct(
        id: "zebra.monthly",
        kind: .autoRenewableSubscription,
        displayName: "Monthly",
        displayPrice: "$2.99",
        price: 2.99,
        currencyCode: "USD",
        subscription: SubscriptionTerms(groupID: "zebra.group", period: BillingPeriod(1, .month))
    )

    /// The first purchase number the tests use; the marketplace numbers new purchases after the highest it holds.
    static let firstID: UInt64 = 7_310_001

    func makeMarketplace(
        entitlements: [Verification<Purchase>] = [],
        unfinished: [Verification<Purchase>] = []
    ) -> InMemoryMarketplace {
        InMemoryMarketplace(
            products: [Self.lifetime, Self.monthly],
            entitlements: entitlements,
            unfinished: unfinished,
            now: { clock.date }
        )
    }

    func makeCenter(
        _ marketplace: InMemoryMarketplace,
        handle: (@Sendable (PurchaseEvent) async throws -> Void)? = nil
    ) -> PurchaseCenter {
        PurchaseCenter(
            marketplace: marketplace,
            log: log,
            clock: clock,
            now: { clock.date },
            handle: handle ?? recorder.closure
        )
    }

    func purchase(
        _ offset: UInt64,
        of product: MarketplaceProduct = lifetime,
        expiresAt expirationDate: Date? = nil,
        isUpgraded: Bool = false
    ) -> Purchase {
        // Signed with the product's name in it, so `expectNothingPersonal()` finds the signed form in any message.
        Sample.purchase(
            Self.firstID + offset,
            of: product,
            expiresAt: expirationDate,
            isUpgraded: isUpgraded,
            signedRepresentation: "header.\(product.id).signature"
        )
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// The token an identifier is written as.
    func token(_ identifier: some CustomStringConvertible) -> String {
        redactor.redact(identifier)
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show a
    /// product, a subscription group or a purchase number.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in ["zebra", "731000", "Lifetime", "Monthly", "9.99", "2.99"] {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
