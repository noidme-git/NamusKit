import Foundation
import NamusKitCore

extension ListingQuery {
    /// The query in its one form, so two queries that search for the same listings are equal: its words trimmed,
    /// their runs of white space made one space, and folded with the kit's text folding in `locale`'s language; a
    /// constraint that holds every listing, an empty ``Constraint/anyOf(_:)`` or a ``Constraint/between(_:)`` open
    /// at both ends, dropped; and a price open at both ends dropped.
    ///
    /// - Parameter locale: The language the words are folded in, for case; nil for none, as a backend that must fold
    ///   the same way for everyone does.
    public func normalized(locale: Locale?) -> ListingQuery {
        var normalized = self
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        normalized.text = TextFolding.fold(words, locale: locale)
        normalized.constraints = constraints.filter { _, constraint in constraint.holdsEveryListing == false }
        if price?.isOpen == true {
            normalized.price = nil
        }
        return normalized
    }

    /// Whether the query searches for the same listings as `other`, in the same order: they're equal once both are
    /// ``normalized(locale:)``.
    ///
    /// - Parameters:
    ///   - other: The other query.
    ///   - locale: The language the words are folded in; nil for none.
    public func isEquivalent(to other: ListingQuery, locale: Locale?) -> Bool {
        normalized(locale: locale) == other.normalized(locale: locale)
    }
}

extension ListingQuery.Constraint {
    /// Whether the constraint leaves every listing in: none of no options, or a span open at both ends.
    var holdsEveryListing: Bool {
        switch self {
        case .anyOf(let options): options.isEmpty
        case .between(let bounds): bounds.isOpen
        case .isOn: false
        }
    }
}

extension ListingQuery.Bounds {
    /// Whether the span is open at both ends, and so holds every number.
    var isOpen: Bool {
        lower == nil && upper == nil
    }
}
