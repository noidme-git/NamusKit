import Foundation
import NamusKitListings
import Testing

/// What's left of an allowance, until when it holds, and where.
struct AllowanceTests {
    /// An allowance of `granted` listings, `used` of them used, until `endDate`.
    static func allowance(granted: Int?, used: Int = 0, endDate: Date? = nil) -> Allowance {
        Allowance(
            id: .sample("free-listings"),
            purpose: .listings,
            granted: granted,
            used: used,
            source: .free,
            endDate: endDate
        )
    }

    @Test("What's left is what was granted less what was used, never below zero, and nil for no limit")
    func remaining() {
        #expect(Self.allowance(granted: 5, used: 2).remaining == 3)
        #expect(Self.allowance(granted: 5, used: 5).remaining == 0)
        #expect(Self.allowance(granted: 5, used: 7).remaining == 0)
        #expect(Self.allowance(granted: nil, used: 7).remaining == nil)
    }

    @Test("An allowance holds until its end, and always when it has none")
    func validUntilItsEnd() {
        #expect(Self.allowance(granted: 5, endDate: Samples.hour(1)).isValid(at: Samples.now))
        #expect(Self.allowance(granted: 5, endDate: Samples.now).isValid(at: Samples.now) == false)
        #expect(Self.allowance(granted: 5).isValid(at: Samples.day(400)))
    }

    @Test("A scope covers the categories it names and those under them, in the regions it names")
    func scope() {
        let sports = ListingCategory.ID.sample("sports")
        let bicyclePath = [sports, Samples.bicycles]
        let homesPath = [ListingCategory.ID.sample("homes"), .sample("flats")]
        let sportsInOneRegion = Allowance.Scope(categoryIDs: [sports], regionCodes: ["region-7"])
        #expect(sportsInOneRegion.covers(categoryPath: bicyclePath, regionCode: "region-7"))
        #expect(sportsInOneRegion.covers(categoryPath: [sports], regionCode: "region-7"))
        #expect(sportsInOneRegion.covers(categoryPath: homesPath, regionCode: "region-7") == false)
        #expect(sportsInOneRegion.covers(categoryPath: bicyclePath, regionCode: "region-8") == false)
        #expect(sportsInOneRegion.covers(categoryPath: bicyclePath, regionCode: nil) == false)
        #expect(Allowance.Scope.everywhere.covers(categoryPath: homesPath, regionCode: nil))
        #expect(Allowance.Scope(regionCodes: ["region-7"]).covers(categoryPath: homesPath, regionCode: "region-7"))
        #expect(Allowance.Scope(categoryIDs: [sports]).covers(categoryPath: bicyclePath, regionCode: nil))
    }
}
