import Foundation
import NamusKitCore

/// What a read of an area asks for, besides its cells: which posts, by what they're about, who posted them and when.
///
/// The values of one field are alternatives, and every field must match:
///
/// ```swift
/// let query = AreaPostQuery(topics: ["bikes", "books"], labels: ["free"])   // bikes or books, given away
/// ```
///
/// Topics and labels are the app's own words, matched exactly as the posts carry them. A query is the app's, and
/// says what a person looks for: the code that reads with one never logs its words or its authors.
public struct AreaPostQuery: Sendable, Hashable {
    /// The topics a post must have one of; empty for any.
    public var topics: Set<String>
    /// The labels a post must have one of; empty for any.
    public var labels: Set<String>
    /// The people a post must be by; nil for anyone, and an empty set for no one.
    public var authors: Set<PersonID>?
    /// The earliest creation date a post may have; nil for any.
    public var since: Date?
    /// Whether a stream of updates starts with the posts already stored; false for only those published after it
    /// starts. A page is always of stored posts.
    public var includesStored: Bool

    /// Creates a query.
    ///
    /// - Parameters:
    ///   - topics: The topics a post must have one of; any by default.
    ///   - labels: The labels a post must have one of; any by default.
    ///   - authors: The people a post must be by; anyone by default.
    ///   - since: The earliest creation date a post may have; any by default.
    ///   - includesStored: Whether a stream of updates starts with the posts already stored; true by default.
    public init(
        topics: Set<String> = [],
        labels: Set<String> = [],
        authors: Set<PersonID>? = nil,
        since: Date? = nil,
        includesStored: Bool = true
    ) {
        self.topics = topics
        self.labels = labels
        self.authors = authors
        self.since = since
        self.includesStored = includesStored
    }
}
