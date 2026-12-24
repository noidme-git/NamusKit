import Foundation
import NamusKitCore

/// What an issuer checked about a person, such as their phone number or a business's registration, and for how long
/// the check holds.
///
/// A mark says what was checked, in the issuer's own words, and never more: "Phone number checked", not "Genuine". A
/// check of one detail says nothing of a person's intent, so a mark is never a claim that someone can be trusted.
/// Whose marks count is a ``TrustPolicy``'s decision: anyone can issue a mark, and the policy weighs only those from
/// the issuers the app trusts.
///
/// The words are the issuer's, already in the person's language when the issuer gives them, and an app shows them as
/// they are. They're about a person, so a log never writes them, nor the people's identifiers but redacted. Pure value
/// code: it doesn't log.
public struct VerificationMark: Sendable, Hashable, Codable, Identifiable {
    /// The issuer's identifier for the mark, unique only among that issuer's marks.
    public var id: ID
    /// What kind of detail was checked.
    public var kind: Kind
    /// What was checked, in the issuer's words, such as "Phone number checked": never a claim such as "Genuine".
    public var checked: String
    /// The person the mark is about.
    public var subject: PersonID
    /// Who checked, and issued the mark.
    public var issuer: PersonID
    /// When the issuer issued the mark, by the issuer's clock.
    public var issuedDate: Date
    /// When the mark stops holding, or nil for a mark with no end.
    public var expirationDate: Date?

    /// Creates a mark that `issuer` issued about `subject`, saying what they checked in their own words.
    ///
    /// - Parameters:
    ///   - id: The issuer's identifier for the mark.
    ///   - kind: What kind of detail was checked.
    ///   - checked: What was checked, in the issuer's words, such as "Phone number checked".
    ///   - subject: The person the mark is about.
    ///   - issuer: Who checked, and issued the mark.
    ///   - issuedDate: When the issuer issued the mark.
    ///   - expirationDate: When the mark stops holding, or nil for one with no end.
    public init(
        id: ID,
        kind: Kind,
        checked: String,
        subject: PersonID,
        issuer: PersonID,
        issuedDate: Date,
        expirationDate: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.checked = checked
        self.subject = subject
        self.issuer = issuer
        self.issuedDate = issuedDate
        self.expirationDate = expirationDate
    }

    /// Whether the mark holds at `date`: until its expiration date, and not at that moment or after it.
    ///
    /// The issued date doesn't hold a mark back, so a mark just issued holds on a device whose clock is behind the
    /// issuer's.
    public func isValid(at date: Date) -> Bool {
        expirationDate.map { date < $0 } ?? true
    }
}

extension VerificationMark {
    /// A mark's identifier, as its issuer names it: 1 to 128 bytes of UTF-8, compared as it is and never shown.
    ///
    /// Marks travel from their issuers, so an identifier is never made on this device, and it's unique only among its
    /// issuer's marks: two issuers may name theirs alike, so a mark is told apart by its issuer and identifier
    /// together.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The issuer's text for the mark.
        public let rawValue: String

        /// Creates a mark's identifier from the issuer's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }
}
