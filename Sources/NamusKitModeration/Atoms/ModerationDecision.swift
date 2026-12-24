import Foundation

/// What an operator decided about something reported or put up for review: what it did, why, whether a person or an
/// automated check decided, and the appeal it offers.
///
/// The reasons are the operator's words, shown as they are; code that logs writes only the outcome. Pure value code:
/// it doesn't log.
public struct ModerationDecision: Sendable, Hashable, Codable {
    /// What the operator did.
    public var outcome: Outcome
    /// Why, in the operator's words.
    public var reasons: [Reason]
    /// When it was made.
    public var decisionDate: Date
    /// Whether an automated check decided rather than a person.
    public var isAutomated: Bool
    /// The appeal offered; nil when there's none.
    public var appeal: Appeal?
    /// The ticket's number an appeal quotes; nil when the decision answers no report.
    public var caseNumber: ReportTicket.Number?

    /// Creates a decision.
    ///
    /// - Parameters:
    ///   - outcome: What the operator did.
    ///   - reasons: Why, in its words; none by default.
    ///   - decisionDate: When it was made.
    ///   - isAutomated: Whether an automated check decided; false by default.
    ///   - appeal: The appeal offered; none by default.
    ///   - caseNumber: The ticket's number an appeal quotes; none by default.
    public init(
        outcome: Outcome,
        reasons: [Reason] = [],
        decisionDate: Date,
        isAutomated: Bool = false,
        appeal: Appeal? = nil,
        caseNumber: ReportTicket.Number? = nil
    ) {
        self.outcome = outcome
        self.reasons = reasons
        self.decisionDate = decisionDate
        self.isAutomated = isAutomated
        self.appeal = appeal
        self.caseNumber = caseNumber
    }
}

extension ModerationDecision {
    /// What an operator did.
    public enum Outcome: String, Sendable, Hashable, Codable, CaseIterable {
        /// Let it go up, or stay up.
        case approved
        /// Turned it down before it went up.
        case rejected
        /// Took it down after it went up.
        case removed
        /// Left it up with less reach, or limited what its owner may do.
        case restricted
        /// Changed it, such as by moving it to another category.
        case amended
        /// Put it back after taking it down.
        case reinstated
        /// Found nothing to act on in a report.
        case dismissed
    }

    /// A reason for a decision, in the operator's words.
    public struct Reason: Sendable, Hashable, Codable, Identifiable {
        /// The reason's identifier, as the operator names it.
        public var id: String
        /// The reason, in the operator's words.
        public var title: String
        /// More about it, in the operator's words; nil for nothing more.
        public var details: String?

        /// Creates a reason.
        ///
        /// - Parameters:
        ///   - id: Its identifier, as the operator names it.
        ///   - title: The reason, in the operator's words.
        ///   - details: More about it; nil for nothing more.
        public init(id: String, title: String, details: String? = nil) {
            self.id = id
            self.title = title
            self.details = details
        }
    }

    /// An appeal against a decision: until when it may be made, how it went, and where to go next.
    public struct Appeal: Sendable, Hashable, Codable {
        /// When the time to appeal ends; nil when it doesn't.
        public var deadlineDate: Date?
        /// Where the appeal is.
        public var state: State
        /// A body outside the operator to appeal to next, when the operator names one.
        public var outsideRoute: URL?

        /// Creates an appeal.
        ///
        /// - Parameters:
        ///   - deadlineDate: When the time to appeal ends; nil when it doesn't.
        ///   - state: Where the appeal is.
        ///   - outsideRoute: A body outside the operator to appeal to next; nil by default.
        public init(deadlineDate: Date? = nil, state: State, outsideRoute: URL? = nil) {
            self.deadlineDate = deadlineDate
            self.state = state
            self.outsideRoute = outsideRoute
        }

        /// Whether an appeal may be made at `date`: it's open and its deadline, if any, is later.
        public func isOpen(at date: Date) -> Bool {
            state == .open && deadlineDate.map { date < $0 } ?? true
        }
    }
}

extension ModerationDecision.Appeal {
    /// Where an appeal is.
    public enum State: String, Sendable, Hashable, Codable, CaseIterable {
        /// Offered, and not made yet.
        case open
        /// Made, and waiting for the operator.
        case pending
        /// Looked at again: the decision stands.
        case upheld
        /// Looked at again: the decision was reversed.
        case overturned
    }
}
