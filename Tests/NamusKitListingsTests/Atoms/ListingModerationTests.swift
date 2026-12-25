import Foundation
import NamusKitListings
import NamusKitModeration
import Testing

/// A listing's moderation: NamusKitModeration's decision, with the fields at fault and the category the listing was
/// moved from beside it, in the form the kit's files keep it, and in the form version 1 kept it.
struct ListingModerationTests {
    /// A decision that moved the listing to another category, with every part filled in.
    static let amended = ListingModeration(
        decision: ModerationDecision(
            outcome: .amended,
            reasons: [.init(id: "wrong-category", title: "Listed in the wrong category", details: "Moved.")],
            decisionDate: Samples.day(-2),
            isAutomated: true,
            appeal: .init(deadlineDate: Samples.day(5), state: .open)
        ),
        fields: [.category],
        previousCategoryID: .sample("sports")
    )

    @Test("It's coded as the decision beside the fields at fault and the category the listing was moved from")
    func codedForm() throws {
        let data = try JSONEncoder().encode(Self.amended)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["decision", "fields", "previousCategoryID"])
        #expect(object["previousCategoryID"] as? String == "sports")
        let decision = try #require(object["decision"] as? [String: Any])
        #expect(Set(decision.keys) == ["outcome", "reasons", "decisionDate", "isAutomated", "appeal"])
        #expect(decision["outcome"] as? String == "amended")
        #expect(decision["decisionDate"] as? Double == Samples.day(-2).timeIntervalSinceReferenceDate)
        let appeal = try #require(decision["appeal"] as? [String: Any])
        #expect(appeal["deadlineDate"] as? Double == Samples.day(5).timeIntervalSinceReferenceDate)
        #expect(try CodableTests.roundTrip(Self.amended) == Self.amended)
    }

    @Test("An amended decision carries the category the listing was moved from, and the listing keeps it")
    func amendedCarriesThePreviousCategory() throws {
        let listing = try CodableTests.roundTrip(Samples.bicycle(moderation: Self.amended))
        #expect(listing.moderation?.decision.outcome == .amended)
        #expect(listing.moderation?.previousCategoryID == .sample("sports"))
        #expect(listing.moderation?.fields == [.category])
        #expect(listing.categoryID == Samples.bicycles)
    }

    @Test(
        "A decision as version 1 kept it is read, its outcome as NamusKitModeration names it",
        arguments: [
            ("approved", ModerationDecision.Outcome.approved), ("rejected", .rejected), ("removed", .removed),
            ("reinstated", .reinstated), ("recategorized", .amended)
        ]
    )
    func firstVersionOutcomes(text: String, outcome: ModerationDecision.Outcome) throws {
        let json = #"{"outcome":"\#(text)","reasons":[],"fields":[],"decisionDate":0,"isAutomated":false}"#
        let read = try JSONDecoder().decode(ListingModeration.self, from: Data(json.utf8))
        #expect(read == ListingModeration(decision: ModerationDecision(outcome: outcome, decisionDate: .referenceDate)))
    }

    @Test("A decision as version 1 kept it keeps its reasons, fields, dates and category, the appeal's end its deadline")
    func firstVersionForm() throws {
        let decided = Samples.day(-2).timeIntervalSinceReferenceDate
        let end = Samples.day(5).timeIntervalSinceReferenceDate
        let json = """
            {"outcome":"recategorized","reasons":[{"id":"wrong-category","title":"Listed in the wrong category",\
            "details":"Moved."}],"fields":[{"category":{}}],"decisionDate":\(decided),"isAutomated":true,\
            "appeal":{"endDate":\(end),"state":"open"},"previousCategoryID":"sports"}
            """
        #expect(try JSONDecoder().decode(ListingModeration.self, from: Data(json.utf8)) == Self.amended)
    }

    @Test("A value in neither form doesn't decode")
    func neitherForm() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ListingModeration.self, from: Data(#"{"fields":[]}"#.utf8))
        }
    }
}

extension Date {
    /// 1 January 2001 at 00:00 UTC, which `JSONEncoder` writes as 0 by default.
    fileprivate static let referenceDate = Date(timeIntervalSinceReferenceDate: 0)
}
