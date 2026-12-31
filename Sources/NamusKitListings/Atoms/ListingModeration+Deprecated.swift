import Foundation
import NamusKitModeration

// The names a listing's moderation had while it was this kit's own ModerationDecision, kept for one minor version as
// forwarders onto ListingModeration and NamusKitModeration's decision.
extension ListingModeration {
    /// Creates a listing's moderation from the parts the kit's own decision had.
    ///
    /// - Parameters:
    ///   - outcome: What the operator did.
    ///   - reasons: Why, in the operator's words.
    ///   - fields: The fields at fault.
    ///   - decisionDate: When it was decided.
    ///   - isAutomated: Whether an automated check decided.
    ///   - appeal: The appeal offered; nil for none.
    ///   - previousCategoryID: The category the listing was moved from; nil unless it was.
    @available(*, deprecated, message: "Use init(decision:fields:previousCategoryID:) instead.")
    public init(
        outcome: ModerationDecision.Outcome,
        reasons: [ModerationDecision.Reason] = [],
        fields: [ListingField] = [],
        decisionDate: Date,
        isAutomated: Bool = false,
        appeal: ModerationDecision.Appeal? = nil,
        previousCategoryID: ListingCategory.ID? = nil
    ) {
        let decision = ModerationDecision(
            outcome: outcome,
            reasons: reasons,
            decisionDate: decisionDate,
            isAutomated: isAutomated,
            appeal: appeal
        )
        self.init(decision: decision, fields: fields, previousCategoryID: previousCategoryID)
    }

    /// What the operator did: the decision's outcome.
    @available(*, deprecated, message: "Use decision.outcome instead.")
    public var outcome: ModerationDecision.Outcome {
        get { decision.outcome }
        set { decision.outcome = newValue }
    }

    /// Why, in the operator's words: the decision's reasons.
    @available(*, deprecated, message: "Use decision.reasons instead.")
    public var reasons: [ModerationDecision.Reason] {
        get { decision.reasons }
        set { decision.reasons = newValue }
    }

    /// When it was decided: the decision's date.
    @available(*, deprecated, message: "Use decision.decisionDate instead.")
    public var decisionDate: Date {
        get { decision.decisionDate }
        set { decision.decisionDate = newValue }
    }

    /// Whether an automated check decided: the decision's.
    @available(*, deprecated, message: "Use decision.isAutomated instead.")
    public var isAutomated: Bool {
        get { decision.isAutomated }
        set { decision.isAutomated = newValue }
    }

    /// The appeal offered: the decision's.
    @available(*, deprecated, message: "Use decision.appeal instead.")
    public var appeal: ModerationDecision.Appeal? {
        get { decision.appeal }
        set { decision.appeal = newValue }
    }
}

extension ModerationDecision.Outcome {
    /// Moved to another category: an amendment, with the category it was moved from in a listing's moderation.
    @available(*, deprecated, message: "Use amended, with ListingModeration's previousCategoryID, instead.")
    public static var recategorized: Self {
        .amended
    }
}

extension ModerationDecision.Appeal {
    /// When the time to appeal ends: the appeal's deadline.
    @available(*, deprecated, message: "Use deadlineDate instead.")
    public var endDate: Date? {
        get { deadlineDate }
        set { deadlineDate = newValue }
    }

    /// Creates an appeal whose time ends at `endDate`.
    ///
    /// - Parameters:
    ///   - endDate: When the time to appeal ends; nil when it doesn't.
    ///   - state: Where the appeal is.
    @available(*, deprecated, message: "Use init(deadlineDate:state:outsideRoute:) instead.")
    public init(endDate: Date?, state: State) {
        self.init(deadlineDate: endDate, state: state)
    }
}
