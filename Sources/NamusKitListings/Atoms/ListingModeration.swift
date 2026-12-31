import Foundation
import NamusKitModeration

/// The marketplace's latest decision about a listing: the operator's decision, as NamusKitModeration holds it for any
/// app, with what's a listing's own beside it: the fields at fault, and the category the listing was moved from when
/// the decision amended it.
///
/// ```swift
/// if listing.moderation?.decision.outcome == .amended, let from = listing.moderation?.previousCategoryID {
///     showMoved(from: from, to: listing.categoryID)
/// }
/// ```
///
/// The decision's reasons are the operator's words, shown as they are. Pure value code: it doesn't log, and code that
/// logs writes only the decision's outcome.
public struct ListingModeration: Sendable, Hashable, Codable {
    /// What the operator decided, why, when, and the appeal it offers.
    public var decision: ModerationDecision
    /// The fields at fault, so a form can point at them.
    public var fields: [ListingField]
    /// The category the listing was in before an amendment moved it; nil unless one did.
    public var previousCategoryID: ListingCategory.ID?

    /// Creates a listing's moderation.
    ///
    /// - Parameters:
    ///   - decision: What the operator decided.
    ///   - fields: The fields at fault; none by default.
    ///   - previousCategoryID: The category the listing was moved from; nil, the default, unless it was.
    public init(
        decision: ModerationDecision,
        fields: [ListingField] = [],
        previousCategoryID: ListingCategory.ID? = nil
    ) {
        self.decision = decision
        self.fields = fields
        self.previousCategoryID = previousCategoryID
    }

    /// Decodes a listing's moderation: the decision beside the listing's fields, or the form files of version 1 kept,
    /// the decision's fields beside the listing's, with "recategorized" for an amendment and `endDate` for an appeal's
    /// deadline.
    ///
    /// - Throws: `DecodingError` when the value holds neither form.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.decision) else {
            self = try FirstVersionModeration(from: decoder).moderation
            return
        }
        decision = try container.decode(ModerationDecision.self, forKey: .decision)
        fields = try container.decode([ListingField].self, forKey: .fields)
        previousCategoryID = try container.decodeIfPresent(ListingCategory.ID.self, forKey: .previousCategoryID)
    }

    private enum CodingKeys: String, CodingKey {
        case decision
        case fields
        case previousCategoryID
    }
}

/// A listing's moderation as files of version 1 kept it, before the decision moved to NamusKitModeration: the
/// decision's fields beside the listing's.
private struct FirstVersionModeration: Decodable {
    var outcome: FirstVersionOutcome
    var reasons: [ModerationDecision.Reason]
    var fields: [ListingField]
    var decisionDate: Date
    var isAutomated: Bool
    var appeal: FirstVersionAppeal?
    var previousCategoryID: ListingCategory.ID?

    /// The moderation it holds: a recategorization is an amendment, and an appeal's end its deadline.
    var moderation: ListingModeration {
        let decision = ModerationDecision(
            outcome: outcome.outcome,
            reasons: reasons,
            decisionDate: decisionDate,
            isAutomated: isAutomated,
            appeal: appeal.map { ModerationDecision.Appeal(deadlineDate: $0.endDate, state: $0.state) }
        )
        return ListingModeration(decision: decision, fields: fields, previousCategoryID: previousCategoryID)
    }
}

/// The outcomes version 1 knew.
private enum FirstVersionOutcome: String, Decodable {
    case approved, rejected, removed, reinstated, recategorized

    /// The outcome as NamusKitModeration names it.
    var outcome: ModerationDecision.Outcome {
        switch self {
        case .approved: .approved
        case .rejected: .rejected
        case .removed: .removed
        case .reinstated: .reinstated
        case .recategorized: .amended
        }
    }
}

/// An appeal as version 1 kept it: `endDate` for its deadline.
private struct FirstVersionAppeal: Decodable {
    var endDate: Date?
    var state: ModerationDecision.Appeal.State
}
