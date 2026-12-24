import Foundation
import NamusKitCore

/// What an operator denies: subjects by their identifiers, and people, whose every subject it denies.
///
/// ```swift
/// if list.denies(.message(messageID, in: conversationID, author: sender)) { hide() }
/// ```
///
/// Its identifiers are personal data: code that logs writes them only redacted. Pure value code: it doesn't log.
public struct DenyList: Sendable, Hashable, Codable {
    /// The subjects denied, by their identifiers: anything sitting in one is denied with it.
    public var subjects: Set<ContentID>
    /// The people denied: everything they made is denied with them.
    public var people: Set<PersonID>
    /// When the operator last changed the list; nil when it doesn't say.
    public var updatedDate: Date?

    /// Creates a list.
    ///
    /// - Parameters:
    ///   - subjects: The subjects denied, by their identifiers; none by default.
    ///   - people: The people denied; none by default.
    ///   - updatedDate: When the operator last changed it; nil when it doesn't say.
    public init(subjects: Set<ContentID> = [], people: Set<PersonID> = [], updatedDate: Date? = nil) {
        self.subjects = subjects
        self.people = people
        self.updatedDate = updatedDate
    }

    /// Whether the list denies `subject`: by its own identifier, by who made it, or by where it sits.
    ///
    /// - Parameter subject: The subject to check.
    public func denies(_ subject: ReportSubject) -> Bool {
        subjects.contains(subject.subjectID)
            || subject.context.map(subjects.contains) == true
            || subject.owner.map(people.contains) == true
    }
}
