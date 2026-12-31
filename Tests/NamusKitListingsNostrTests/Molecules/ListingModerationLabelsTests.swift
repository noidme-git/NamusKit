import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitModeration
import Testing

/// The operator's labels on a listing as the listing's moderation: the coarse words alone, "removed", "held" and
/// "warning", from the operator's keys in its namespace, on the listing's address. A label from anyone else, in another
/// namespace, on another listing or of another word is no decision, and a decision carries no reason.
struct ListingModerationLabelsTests {
    /// The sample operator, as an operator feed names the issuer of its labels.
    static let operatorID = Samples.person(Samples.moderator)
    /// The operator's namespace, as its configuration names it.
    static let namespace = "example.moderation"
    /// The mapper of the sample operator's labels.
    static let labels = ListingModerationLabels(operators: [operatorID], namespace: namespace)

    /// The seller's listing, by its address, as a label names it.
    static var subject: ContentID {
        .sample(Samples.listingID.rawValue)
    }

    /// A label of `value`, put on `subject` by `issuer` in `namespace`, `age` seconds before the samples' moment.
    static func label(
        _ value: String,
        issuer: PersonID = operatorID,
        namespace: String = namespace,
        on subject: ContentID = subject,
        age: TimeInterval = 60
    ) -> ContentLabel {
        ContentLabel(
            subjectID: subject,
            namespace: namespace,
            value: value,
            issuer: issuer,
            issuedDate: Samples.now.addingTimeInterval(-age)
        )
    }

    @Test(
        "Each coarse word is a decision dated by its label: removed takes a listing down, held and warning restrict it",
        arguments: [
            ("removed", ModerationDecision.Outcome.removed),
            ("held", .restricted),
            ("warning", .restricted)
        ]
    )
    func coarseWords(_ value: String, _ outcome: ModerationDecision.Outcome) {
        let moderation = Self.labels.moderation(of: Samples.listingID, from: [Self.label(value)])

        #expect(moderation == ListingModeration(
            decision: ModerationDecision(outcome: outcome, decisionDate: Samples.now.addingTimeInterval(-60))
        ))
    }

    @Test("A removal outweighs held and warning, whichever came last, dated by the newest label of its outcome's words")
    func removalOutweighs() {
        let removed = Self.labels.moderation(of: Samples.listingID, from: [
            Self.label("warning", age: 10),
            Self.label("removed", age: 500),
            Self.label("held", age: 60),
            Self.label("removed", age: 300)
        ])
        let restricted = Self.labels.moderation(of: Samples.listingID, from: [
            Self.label("held", age: 60),
            Self.label("warning", age: 10),
            Self.label("held", age: 30)
        ])

        #expect(removed?.decision.outcome == .removed)
        #expect(removed?.decision.decisionDate == Samples.now.addingTimeInterval(-300))
        #expect(restricted?.decision.outcome == .restricted)
        #expect(restricted?.decision.decisionDate == Samples.now.addingTimeInterval(-10))
    }

    @Test("A label by a key not the operator's, in another namespace, on another listing or of another word is none")
    func othersIgnored() {
        let another: ContentID = .sample("30402:\(Samples.buyer.publicKey.hexEncodedString()):another")
        let ignored = [
            Self.label("removed", issuer: Samples.person(Samples.buyer)),
            Self.label("removed", namespace: "another.moderation"),
            Self.label("removed", on: another),
            Self.label("approved"),
            Self.label("rejected"),
            Self.label("Removed")
        ]

        for label in ignored {
            #expect(Self.labels.moderation(of: Samples.listingID, from: [label]) == nil, "\(label.value)")
        }
        #expect(Self.labels.moderation(of: Samples.listingID, from: ignored + [Self.label("warning")])?
            .decision.outcome == .restricted)
        #expect(Self.labels.moderation(of: Samples.listingID, from: []) == nil)
    }

    @Test("A public label gives no reason: the decision has none, names no case, offers no appeal, points at no field")
    func noReasons() throws {
        let moderation = try #require(Self.labels.moderation(of: Samples.listingID, from: [Self.label("removed")]))

        #expect(moderation.decision.reasons.isEmpty)
        #expect(moderation.decision.isAutomated == false)
        #expect(moderation.decision.appeal == nil)
        #expect(moderation.decision.caseNumber == nil)
        #expect(moderation.fields.isEmpty)
        #expect(moderation.previousCategoryID == nil)
    }
}
