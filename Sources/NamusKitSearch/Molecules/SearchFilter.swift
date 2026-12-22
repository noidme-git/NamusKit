import Foundation
import NamusKitCore

/// Which documents a search, a count or a removal covers: every document, narrowed by kind, container and date.
///
/// A part left nil doesn't narrow; the parts that are set must all hold.
///
/// ```swift
/// // A conversation's messages from before a date.
/// let expired = SearchFilter(kinds: [.message], containers: [conversationID], dates: .distantPast..<cutoff)
/// try await index.removeAll(matching: expired)
/// ```
public struct SearchFilter: Sendable, Hashable {
    /// The kinds of document covered, or nil for every kind. An empty set covers nothing.
    public var kinds: Set<SearchDocument.Kind>?

    /// The containers whose documents are covered, or nil for documents in any container or none. An empty set covers
    /// nothing.
    public var containers: Set<String>?

    /// The dates covered, or nil for every date: a document is covered when its date is at or after the lower bound
    /// and before the upper one.
    public var dates: Range<Date>?

    /// Creates a filter.
    ///
    /// - Parameters:
    ///   - kinds: The kinds of document covered, or nil for every kind.
    ///   - containers: The containers whose documents are covered, or nil for documents in any container or none.
    ///   - dates: The dates covered, or nil for every date.
    public init(kinds: Set<SearchDocument.Kind>? = nil, containers: Set<String>? = nil, dates: Range<Date>? = nil) {
        self.kinds = kinds
        self.containers = containers
        self.dates = dates
    }

    /// Every document.
    public static let all = SearchFilter()

    /// The documents of one kind.
    public static func kind(_ kind: SearchDocument.Kind) -> SearchFilter {
        SearchFilter(kinds: [kind])
    }

    /// The documents in one container.
    public static func container(_ container: String) -> SearchFilter {
        SearchFilter(containers: [container])
    }

    /// Whether no document can be covered: a set is empty, or the dates are.
    var coversNothing: Bool {
        kinds?.isEmpty == true || containers?.isEmpty == true || dates?.isEmpty == true
    }
}

/// A filter as SQL: conditions on the table `documents`, named `d`, each starting with `AND`, and the values they bind.
struct FilterCondition {
    /// The conditions, to follow a `WHERE` clause; empty for a filter that doesn't narrow.
    private(set) var sql = ""

    /// The values the conditions bind, in order.
    private(set) var values: [SQLiteValue] = []

    init(_ filter: SearchFilter) {
        if let kinds = filter.kinds {
            addMembership(of: "d.kind", in: kinds.map(\.rawValue))
        }
        if let containers = filter.containers {
            addMembership(of: "d.container", in: Array(containers))
        }
        if let dates = filter.dates {
            // As `documents` keeps dates: in seconds since 2001, exactly as `Date` keeps them.
            sql += " AND d.date >= ? AND d.date < ?"
            values += [
                .real(dates.lowerBound.timeIntervalSinceReferenceDate),
                .real(dates.upperBound.timeIntervalSinceReferenceDate)
            ]
        }
    }

    private mutating func addMembership(of column: String, in members: [String]) {
        // Sorted, so the same filter always makes the same SQL.
        let members = members.sorted()
        sql += " AND \(column) IN (\(Array(repeating: "?", count: members.count).joined(separator: ", ")))"
        values += members.map(SQLiteValue.text)
    }
}
