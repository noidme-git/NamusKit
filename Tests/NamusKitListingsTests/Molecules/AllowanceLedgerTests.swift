import Foundation
import NamusKitListings
import Testing

/// Which allowance a person would use for something metered, before they try: none needed, one without a limit, one
/// with uses left, or none left.
struct AllowanceLedgerTests {
    static let sports = ListingCategory.ID.sample("sports")
    static let homes = ListingCategory.ID.sample("homes")
    /// A bicycle's place in the tree: sports, then bicycles.
    static let bicyclePath = [sports, Samples.bicycles]

    /// An allowance of `granted` listings, `used` of them used.
    static func allowance(
        _ id: String,
        purpose: Allowance.Purpose = .listings,
        scope: Allowance.Scope = .everywhere,
        granted: Int?,
        used: Int = 0,
        source: Allowance.Source = .free,
        endDate: Date? = nil,
        renewalDate: Date? = nil
    ) -> Allowance {
        Allowance(
            id: .sample(id),
            purpose: purpose,
            scope: scope,
            granted: granted,
            used: used,
            source: source,
            endDate: endDate,
            renewalDate: renewalDate
        )
    }

    /// The choice for a listing of a bicycle in region 7, now.
    static func choice(
        _ ledger: AllowanceLedger,
        for purpose: Allowance.Purpose = .listings,
        categoryPath: [ListingCategory.ID] = bicyclePath,
        regionCode: String? = "region-7",
        holds: [Allowance.ID: Int] = [:]
    ) -> AllowanceLedger.Choice {
        ledger.choice(for: purpose, categoryPath: categoryPath, regionCode: regionCode, at: Samples.now, holds: holds)
    }

    @Test("Nothing is needed when the marketplace grants no allowance for the purpose")
    func notRequired() {
        let top = Allowance.Purpose.placement(.sample("top"))
        let ledger = AllowanceLedger([Self.allowance("free-listings", granted: 5)])
        #expect(Self.choice(ledger, for: top) == .notRequired)
        #expect(Self.choice(AllowanceLedger([])) == .notRequired)
    }

    @Test("An allowance without a limit wins over one with uses left")
    func unlimitedWins() {
        let ledger = AllowanceLedger([
            Self.allowance("free-listings", granted: 5),
            Self.allowance("unlimited-listings", granted: nil, source: .package(.sample("pro")))
        ])
        #expect(Self.choice(ledger) == .unlimited(.sample("unlimited-listings")))
    }

    @Test("An allowance counts where its scope covers the category, or one above it, and the region")
    func scope() {
        let ledger = AllowanceLedger([
            Self.allowance("homes-only", scope: .init(categoryIDs: [Self.homes]), granted: 9),
            Self.allowance("region-8-only", scope: .init(regionCodes: ["region-8"]), granted: 9),
            Self.allowance("sports-in-region-7", scope: .init(categoryIDs: [Self.sports], regionCodes: ["region-7"]),
                           granted: 3, used: 1)
        ])
        #expect(Self.choice(ledger) == .available(.sample("sports-in-region-7"), remaining: 2))
        #expect(Self.choice(ledger, regionCode: "region-8") == .available(.sample("region-8-only"), remaining: 9))
        #expect(Self.choice(ledger, categoryPath: [Self.homes], regionCode: nil)
                    == .available(.sample("homes-only"), remaining: 9))
    }

    @Test("An allowance past its end date isn't chosen")
    func endedAllowanceIsSkipped() {
        let ledger = AllowanceLedger([
            Self.allowance("ended", granted: 5, endDate: Samples.now),
            Self.allowance("ended-unlimited", granted: nil, endDate: Samples.hour(-1)),
            Self.allowance("current", granted: 5, endDate: Samples.hour(1))
        ])
        #expect(Self.choice(ledger) == .available(.sample("current"), remaining: 5))
    }

    @Test("Ending soonest takes the allowance that ends first, one without an end last, then the free one")
    func endingSoonest() {
        let package = Allowance.Source.package(.sample("bundle-10"))
        let ledger = AllowanceLedger([
            Self.allowance("never-ends", granted: 5),
            Self.allowance("bought-ends-in-a-week", granted: 5, source: package, endDate: Samples.day(7)),
            Self.allowance("free-ends-in-a-week", granted: 5, endDate: Samples.day(7)),
            Self.allowance("ends-tomorrow", granted: 5, source: package, endDate: Samples.day(1))
        ])
        #expect(Self.choice(ledger) == .available(.sample("ends-tomorrow"), remaining: 5))

        let withoutTomorrow = AllowanceLedger(Array(ledger.allowances.prefix(3)))
        #expect(Self.choice(withoutTomorrow) == .available(.sample("free-ends-in-a-week"), remaining: 5))
        #expect(Self.choice(AllowanceLedger([ledger.allowances[0]]))
                    == .available(.sample("never-ends"), remaining: 5))
    }

    @Test("Free first takes a free allowance before a bought one, then the one that ends first")
    func freeFirst() {
        let package = Allowance.Source.package(.sample("bundle-10"))
        let allowances = [
            Self.allowance("bought-ends-tomorrow", granted: 5, source: package, endDate: Samples.day(1)),
            Self.allowance("free-never-ends", granted: 5),
            Self.allowance("free-ends-in-a-week", granted: 5, endDate: Samples.day(7))
        ]
        let ledger = AllowanceLedger(allowances, order: .freeFirst)
        #expect(Self.choice(ledger) == .available(.sample("free-ends-in-a-week"), remaining: 5))
        #expect(Self.choice(AllowanceLedger(allowances)) == .available(.sample("bought-ends-tomorrow"), remaining: 5))
    }

    @Test("Uses held by changes still on their way count as used, and can use an allowance up")
    func holds() {
        let ledger = AllowanceLedger([
            Self.allowance("ends-tomorrow", granted: 2, endDate: Samples.day(1)),
            Self.allowance("ends-next-week", granted: 3, used: 1, endDate: Samples.day(7))
        ])
        #expect(Self.choice(ledger, holds: [.sample("ends-tomorrow"): 1])
                    == .available(.sample("ends-tomorrow"), remaining: 1))
        #expect(Self.choice(ledger, holds: [.sample("ends-tomorrow"): 2])
                    == .available(.sample("ends-next-week"), remaining: 2))
        #expect(Self.choice(ledger, holds: [.sample("ends-tomorrow"): 2, .sample("ends-next-week"): 2])
                    == .exhausted(renewalDate: nil))
    }

    @Test("With none left, the choice says when the first allowance that covers the listing renews")
    func exhaustedReportsTheEarliestRenewal() {
        let ledger = AllowanceLedger([
            Self.allowance("renews-in-a-month", granted: 5, used: 5, renewalDate: Samples.day(30)),
            Self.allowance("used-up", granted: 1, used: 1),
            Self.allowance("renews-in-a-week", granted: 5, used: 6, renewalDate: Samples.day(7)),
            Self.allowance("homes-renews-tomorrow", scope: .init(categoryIDs: [Self.homes]), granted: 1, used: 1,
                           renewalDate: Samples.day(1))
        ])
        #expect(Self.choice(ledger) == .exhausted(renewalDate: Samples.day(7)))
        #expect(Self.choice(AllowanceLedger([ledger.allowances[1]])) == .exhausted(renewalDate: nil))
    }

    @Test("An allowance is chosen only for its own purpose")
    func purposeMatches() {
        let top = Allowance.Purpose.placement(.sample("top"))
        let highlight = Allowance.Purpose.placement(.sample("highlight"))
        let ledger = AllowanceLedger([
            Self.allowance("tops", purpose: top, granted: 2),
            Self.allowance("listings", granted: 9)
        ])
        #expect(Self.choice(ledger, for: top) == .available(.sample("tops"), remaining: 2))
        #expect(Self.choice(ledger, for: highlight) == .notRequired)
        #expect(Self.choice(ledger) == .available(.sample("listings"), remaining: 9))
    }
}
