import Foundation
import NamusKitCore

/// A report a person files: what it's about, the reason they chose from the operator's catalogue, their own words,
/// their answers to the reason's questions and the evidence they attach.
///
/// What a person can put in a report is bounded by ``Limits``, so a report never grows past what an operator takes:
/// ``validated(limits:)`` refuses one past them before it's sent.
///
/// ```swift
/// let report = try Report(subject: subject, reasonID: reason.id, details: words, creationDate: now()).validated()
/// ```
///
/// The details and answers are the person's own words, and the subject's identifiers are personal data: code that logs
/// writes none of them, and an identifier only redacted. Pure value code: it doesn't log.
public struct Report: Sendable, Hashable, Codable, Identifiable {
    /// The report's identifier, made on the device, from which its ticket's number comes.
    public var id: ID
    /// What the report is about.
    public var subject: ReportSubject
    /// The reason the person chose, from the operator's catalogue.
    public var reasonID: ReportCatalogue.Reason.ID
    /// What the person wrote about it, in their own words; empty when they wrote nothing. Never logged.
    public var details: String
    /// The person's answers to the questions the reason asks.
    public var answers: Answers
    /// What the person attached to show what happened.
    public var evidence: [Evidence]
    /// When the person made the report.
    public var creationDate: Date
    /// Whether the report is filed anonymously, so the operator never learns who filed it. A ``ReportDesk`` sets it as
    /// it files a report whose reason is anonymous, so the report travels so whatever a later catalogue says; the
    /// service that sends it honours it as it honours the reason's. False by default, and then left out of its JSON.
    public var isAnonymous: Bool

    /// Creates a report.
    ///
    /// - Parameters:
    ///   - id: Its identifier; a new, random one by default.
    ///   - subject: What it's about.
    ///   - reasonID: The reason chosen from the operator's catalogue.
    ///   - details: The person's own words; none by default.
    ///   - answers: Their answers to the reason's questions; none by default.
    ///   - evidence: What they attach; nothing by default.
    ///   - creationDate: When they made it.
    ///   - isAnonymous: Whether it's filed anonymously; false by default, and set by the desk for an anonymous reason.
    public init(
        id: ID = ID(),
        subject: ReportSubject,
        reasonID: ReportCatalogue.Reason.ID,
        details: String = "",
        answers: Answers = Answers(),
        evidence: [Evidence] = [],
        creationDate: Date,
        isAnonymous: Bool = false
    ) {
        self.id = id
        self.subject = subject
        self.reasonID = reasonID
        self.details = details
        self.answers = answers
        self.evidence = evidence
        self.creationDate = creationDate
        self.isAnonymous = isAnonymous
    }

    /// The report, once it's known to be within `limits`.
    ///
    /// - Parameter limits: How much a person may put in a report; the kit's defaults unless the app sets its own.
    /// - Throws: ``ModerationError/invalidReport`` when the details or the contact are longer, or the links or evidence
    ///   more, than `limits` allow.
    public func validated(limits: Limits = Limits()) throws(ModerationError) -> Report {
        guard details.count <= limits.maximumDetailsLength,
              (answers.contact?.count ?? 0) <= limits.maximumContactLength,
              answers.links.count <= limits.maximumLinks,
              evidence.count <= limits.maximumEvidence
        else { throw .invalidReport }
        return self
    }
}

extension Report {
    private enum CodingKeys: String, CodingKey {
        case id, subject, reasonID, details, answers, evidence, creationDate, isAnonymous
    }

    /// Reads a report from its JSON: one written before ``isAnonymous`` was, or without it, isn't anonymous.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(ID.self, forKey: .id)
        subject = try container.decode(ReportSubject.self, forKey: .subject)
        reasonID = try container.decode(ReportCatalogue.Reason.ID.self, forKey: .reasonID)
        details = try container.decode(String.self, forKey: .details)
        answers = try container.decode(Answers.self, forKey: .answers)
        evidence = try container.decode([Evidence].self, forKey: .evidence)
        creationDate = try container.decode(Date.self, forKey: .creationDate)
        isAnonymous = try container.decodeIfPresent(Bool.self, forKey: .isAnonymous) ?? false
    }

    /// Writes the report as JSON, ``isAnonymous`` only when it's true.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(subject, forKey: .subject)
        try container.encode(reasonID, forKey: .reasonID)
        try container.encode(details, forKey: .details)
        try container.encode(answers, forKey: .answers)
        try container.encode(evidence, forKey: .evidence)
        try container.encode(creationDate, forKey: .creationDate)
        if isAnonymous {
            try container.encode(true, forKey: .isAnonymous)
        }
    }

    /// A report's identifier, made on the device: 1 to 128 bytes of UTF-8, compared as it is and never shown. It's
    /// coded as that text, and the operator works out the report's ticket number from it as the device does.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a new, random identifier.
        public init() {
            self = .random()
        }

        /// Creates an identifier from its text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// A person's answers to the questions a reason asks, beyond what they wrote. Each is the person's own, and
    /// never logged.
    public struct Answers: Sendable, Hashable, Codable {
        /// Whether they report for someone else; nil when the reason doesn't ask.
        public var isOnBehalf: Bool?
        /// How the operator may reach them about the report, in their words; nil when they gave nothing.
        public var contact: String?
        /// Links they give to show where the problem is.
        public var links: [URL]

        /// Creates answers.
        ///
        /// - Parameters:
        ///   - isOnBehalf: Whether they report for someone else; nil when the reason doesn't ask.
        ///   - contact: How the operator may reach them; nil for nothing.
        ///   - links: Links to where the problem is; none by default.
        public init(isOnBehalf: Bool? = nil, contact: String? = nil, links: [URL] = []) {
            self.isOnBehalf = isOnBehalf
            self.contact = contact
            self.links = links
        }
    }

    /// How much a person may put in a report, so a report stays within what an operator takes.
    public struct Limits: Sendable, Hashable {
        /// The most characters the details may hold, counted as a person sees them. 2,000 by default.
        public var maximumDetailsLength: Int
        /// The most characters the answers' contact may hold, counted as a person sees them. 254 by default, an email
        /// address's longest.
        public var maximumContactLength: Int
        /// The most links the answers may give. 5 by default.
        public var maximumLinks: Int
        /// The most pieces of evidence a report may carry. 10 by default.
        public var maximumEvidence: Int

        /// Creates limits.
        ///
        /// - Parameters:
        ///   - maximumDetailsLength: The most characters of details; 2,000 by default.
        ///   - maximumContactLength: The most characters of contact; 254 by default.
        ///   - maximumLinks: The most links; 5 by default.
        ///   - maximumEvidence: The most pieces of evidence; 10 by default.
        public init(
            maximumDetailsLength: Int = 2_000,
            maximumContactLength: Int = 254,
            maximumLinks: Int = 5,
            maximumEvidence: Int = 10
        ) {
            self.maximumDetailsLength = maximumDetailsLength
            self.maximumContactLength = maximumContactLength
            self.maximumLinks = maximumLinks
            self.maximumEvidence = maximumEvidence
        }
    }
}
