import Foundation

/// A decision the marketplace's moderators made about a listing: what they did, why, which fields were at fault,
/// and whether the owner may appeal.
///
/// The reasons are the backend's words, shown as they are; code that logs writes only the outcome.
public struct ModerationDecision: Sendable, Hashable, Codable {
    /// What the moderators did.
    public var outcome: Outcome
    /// Why, in the backend's words.
    public var reasons: [Reason]
    /// The fields at fault, so a form can point at them.
    public var fields: [ListingField]
    /// When the decision was made.
    public var decisionDate: Date
    /// Whether an automated check made the decision rather than a person.
    public var isAutomated: Bool
    /// The appeal the owner is offered; nil when there's none.
    public var appeal: Appeal?
    /// The category the listing was in before the moderators moved it; nil unless they did.
    public var previousCategoryID: ListingCategory.ID?

    /// Creates a decision.
    ///
    /// - Parameters:
    ///   - outcome: What the moderators did.
    ///   - reasons: Why, in the backend's words.
    ///   - fields: The fields at fault.
    ///   - decisionDate: When it was made.
    ///   - isAutomated: Whether an automated check made it.
    ///   - appeal: The appeal offered; nil for none.
    ///   - previousCategoryID: The category the listing was moved from; nil unless it was.
    public init(
        outcome: Outcome,
        reasons: [Reason] = [],
        fields: [ListingField] = [],
        decisionDate: Date,
        isAutomated: Bool = false,
        appeal: Appeal? = nil,
        previousCategoryID: ListingCategory.ID? = nil
    ) {
        self.outcome = outcome
        self.reasons = reasons
        self.fields = fields
        self.decisionDate = decisionDate
        self.isAutomated = isAutomated
        self.appeal = appeal
        self.previousCategoryID = previousCategoryID
    }

    /// What the moderators did.
    public enum Outcome: String, Sendable, Hashable, Codable, CaseIterable {
        /// Let the listing go live.
        case approved
        /// Turned it down before it went live.
        case rejected
        /// Took it down after it went live.
        case removed
        /// Put it back after taking it down.
        case reinstated
        /// Moved it to another category.
        case recategorized
    }

    /// A reason for a decision, in the backend's words.
    public struct Reason: Sendable, Hashable, Codable, Identifiable {
        /// The reason's identifier, as the backend names it.
        public var id: String
        /// The reason, in the backend's words.
        public var title: String
        /// More about it, in the backend's words; nil for nothing more.
        public var details: String?

        /// Creates a reason.
        ///
        /// - Parameters:
        ///   - id: Its identifier, as the backend names it.
        ///   - title: The reason, in the backend's words.
        ///   - details: More about it; nil for nothing more.
        public init(id: String, title: String, details: String? = nil) {
            self.id = id
            self.title = title
            self.details = details
        }
    }

    /// An appeal against a decision: until when the owner may make it, and how it went.
    public struct Appeal: Sendable, Hashable, Codable {
        /// When the time to appeal ends; nil when it doesn't.
        public var endDate: Date?
        /// Where the appeal is.
        public var state: State

        /// Creates an appeal.
        ///
        /// - Parameters:
        ///   - endDate: When the time to appeal ends; nil when it doesn't.
        ///   - state: Where the appeal is.
        public init(endDate: Date? = nil, state: State) {
            self.endDate = endDate
            self.state = state
        }

        /// Whether the owner may appeal at `date`: the appeal is open and its time hasn't ended.
        public func isOpen(at date: Date) -> Bool {
            state == .open && endDate.map { date < $0 } ?? true
        }
    }
}

extension ModerationDecision.Appeal {
    /// Where an appeal is.
    public enum State: String, Sendable, Hashable, Codable, CaseIterable {
        /// Offered, and not made yet.
        case open
        /// Made, and waiting for the moderators.
        case pending
        /// Looked at again: the decision stands.
        case upheld
        /// Looked at again: the decision was reversed.
        case overturned
    }
}
