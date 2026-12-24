import Foundation
import NamusKitCore

/// A label someone put on a subject, such as an operator marking an item as removed, in a namespace they name.
///
/// Its namespace and value are the issuer's, compared as they are and never shown as they are: the app maps them to
/// its own words. Its identifiers are personal data: code that logs writes them only redacted. Pure value code: it
/// doesn't log.
public struct ContentLabel: Sendable, Hashable, Codable {
    /// The identifier of the subject labelled.
    public var subjectID: ContentID
    /// The vocabulary the value belongs to, as the issuer names it.
    public var namespace: String
    /// The label, within its namespace.
    public var value: String
    /// Who put the label on.
    public var issuer: PersonID
    /// When they put it on.
    public var issuedDate: Date

    /// Creates a label.
    ///
    /// - Parameters:
    ///   - subjectID: The subject labelled.
    ///   - namespace: The vocabulary the value belongs to.
    ///   - value: The label, within its namespace.
    ///   - issuer: Who put it on.
    ///   - issuedDate: When they put it on.
    public init(subjectID: ContentID, namespace: String, value: String, issuer: PersonID, issuedDate: Date) {
        self.subjectID = subjectID
        self.namespace = namespace
        self.value = value
        self.issuer = issuer
        self.issuedDate = issuedDate
    }
}
