import Foundation

/// A report as the person who filed it follows it: its number, where it is, and the operator's decision once there's
/// one.
///
/// Its number is worked out from the report's identifier, so a ticket has it from the moment it's filed, before the
/// report is sent. Its subject's identifiers are personal data: code that logs writes them only redacted. Pure value
/// code: it doesn't log.
public struct ReportTicket: Sendable, Hashable, Codable, Identifiable {
    /// The identifier of the report this ticket follows.
    public let id: Report.ID
    /// What the report is about.
    public var subject: ReportSubject
    /// The reason the report gave, from the operator's catalogue.
    public var reasonID: ReportCatalogue.Reason.ID
    /// Where the report is.
    public var state: State
    /// When the person filed it.
    public var filedDate: Date
    /// When the operator said it has the report; nil until then.
    public var acknowledgedDate: Date?
    /// When the operator promised to decide by, as it said; nil when it made no promise.
    public var dueDate: Date?
    /// What the operator decided; nil until it has.
    public var decision: ModerationDecision?
    /// The digest of the report as it was filed, its ``Report/recordDigest``, which the operator's updates are matched
    /// against; nil for a ticket made without it. It stands for the person's own words: never logged.
    public var recordDigest: String?

    /// The ticket's number, which the person quotes to the operator: its report's.
    public var number: Number {
        Number(id)
    }

    /// Creates a ticket.
    ///
    /// - Parameters:
    ///   - id: The identifier of the report it follows, which gives its number.
    ///   - subject: What the report is about.
    ///   - reasonID: The reason it gave.
    ///   - state: Where it is; waiting to be sent by default.
    ///   - filedDate: When the person filed it.
    ///   - acknowledgedDate: When the operator said it has it; nil by default.
    ///   - dueDate: When the operator promised to decide by; nil by default.
    ///   - decision: What the operator decided; nil by default.
    ///   - recordDigest: The digest of the report as filed; nil by default.
    public init(
        id: Report.ID,
        subject: ReportSubject,
        reasonID: ReportCatalogue.Reason.ID,
        state: State = .waiting,
        filedDate: Date,
        acknowledgedDate: Date? = nil,
        dueDate: Date? = nil,
        decision: ModerationDecision? = nil,
        recordDigest: String? = nil
    ) {
        self.id = id
        self.subject = subject
        self.reasonID = reasonID
        self.state = state
        self.filedDate = filedDate
        self.acknowledgedDate = acknowledgedDate
        self.dueDate = dueDate
        self.decision = decision
        self.recordDigest = recordDigest
    }
}

extension ReportTicket {
    /// Where a report is, from the device to the operator's decision.
    public enum State: String, Sendable, Hashable, Codable, CaseIterable {
        /// Filed, and waiting to be sent.
        case waiting
        /// Sent, and taken by the operator's server.
        case sent
        /// The operator said it has the report.
        case acknowledged
        /// The operator decided.
        case decided
        /// The person appealed the decision, and the operator is looking again.
        case appealed
        /// Done with: nothing more will happen.
        case closed
        /// Refused, or a copy of a report already made; filing again makes a new report.
        case failed
    }

    /// What the operator says about a ticket: where it is now, and what it decided.
    public struct Update: Sendable, Hashable, Codable {
        /// The number of the ticket it's about.
        public var number: Number
        /// Where the ticket is now.
        public var state: State
        /// When the operator said so.
        public var date: Date
        /// When the operator promises to decide by; nil when it makes no promise.
        public var dueDate: Date?
        /// What it decided; nil until it has.
        public var decision: ModerationDecision?
        /// The operator's digest of the report as it recorded it, as lowercase hex, to check against the device's
        /// copy; nil when it gives none.
        public var recordDigest: String?

        /// Creates an update.
        ///
        /// - Parameters:
        ///   - number: The ticket's number.
        ///   - state: Where it is now.
        ///   - date: When the operator said so.
        ///   - dueDate: When it promises to decide by; nil by default.
        ///   - decision: What it decided; nil by default.
        ///   - recordDigest: Its digest of the report as recorded; nil by default.
        public init(
            number: Number,
            state: State,
            date: Date,
            dueDate: Date? = nil,
            decision: ModerationDecision? = nil,
            recordDigest: String? = nil
        ) {
            self.number = number
            self.state = state
            self.date = date
            self.dueDate = dueDate
            self.decision = decision
            self.recordDigest = recordDigest
        }
    }
}
