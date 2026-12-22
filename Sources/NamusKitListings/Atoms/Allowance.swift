import Foundation
import NamusKitCore

/// How much of something metered a person may still do on the marketplace, such as post listings or place one at
/// the top, where, and until when.
///
/// The backend is the authority: it grants allowances, counts their use, and refuses what goes over. The kit only
/// lets a screen show what's left before the person tries.
public struct Allowance: Sendable, Hashable, Identifiable, Codable {
    /// The allowance's identifier, as the backend names it.
    public var id: ID
    /// What the allowance is for.
    public var purpose: Purpose
    /// Where it can be used.
    public var scope: Scope
    /// How many uses it grants; nil for no limit.
    public var granted: Int?
    /// How many it has been used.
    public var used: Int
    /// Where it came from: given free, or bought as a package.
    public var source: Source
    /// When it can no longer be used; nil when it doesn't end.
    public var endDate: Date?
    /// When its uses start again from zero; nil when they don't.
    public var renewalDate: Date?

    /// Creates an allowance.
    ///
    /// - Parameters:
    ///   - id: Its identifier.
    ///   - purpose: What it's for.
    ///   - scope: Where it can be used; everywhere by default.
    ///   - granted: How many uses it grants; nil for no limit.
    ///   - used: How many it has been used.
    ///   - source: Where it came from.
    ///   - endDate: When it can no longer be used; nil when it doesn't end.
    ///   - renewalDate: When its uses start again; nil when they don't.
    public init(
        id: ID,
        purpose: Purpose,
        scope: Scope = .everywhere,
        granted: Int?,
        used: Int = 0,
        source: Source,
        endDate: Date? = nil,
        renewalDate: Date? = nil
    ) {
        self.id = id
        self.purpose = purpose
        self.scope = scope
        self.granted = granted
        self.used = used
        self.source = source
        self.endDate = endDate
        self.renewalDate = renewalDate
    }

    /// How many uses are left, never below zero; nil for no limit.
    public var remaining: Int? {
        granted.map { max(0, $0 - used) }
    }

    /// Whether the allowance can be used at `date`: it hasn't ended.
    public func isValid(at date: Date) -> Bool {
        endDate.map { date < $0 } ?? true
    }

    /// An allowance's identifier, as the backend names it: 1 to 128 bytes of UTF-8, compared as it is and never
    /// shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The backend's text for the allowance.
        public let rawValue: String

        /// Creates an allowance's identifier from the backend's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// What an allowance is for.
    public enum Purpose: Sendable, Hashable, Codable {
        /// Posting listings.
        case listings
        /// Placing a listing above others in one kind of placement.
        case placement(Listing.Placement.Kind)
        /// Something else the marketplace meters, in its own words.
        case other(String)
    }

    /// Where an allowance can be used: in some categories and regions, or everywhere.
    public struct Scope: Sendable, Hashable, Codable {
        /// The categories, with the ones under them; empty for every category.
        public var categoryIDs: Set<ListingCategory.ID>
        /// The backend's regions; empty for everywhere.
        public var regionCodes: Set<String>

        /// Every category, everywhere.
        public static let everywhere = Scope()

        /// Creates a scope.
        ///
        /// - Parameters:
        ///   - categoryIDs: The categories, with the ones under them; empty for every category.
        ///   - regionCodes: The backend's regions; empty for everywhere.
        public init(categoryIDs: Set<ListingCategory.ID> = [], regionCodes: Set<String> = []) {
            self.categoryIDs = categoryIDs
            self.regionCodes = regionCodes
        }

        /// Whether the scope covers a listing in the category at the end of `categoryPath`, a path from the top of
        /// the tree, in the region `regionCode`: one of the path's categories is in the scope, or it names none, and
        /// the region is in it, or it names none. A listing in no known region is covered only by a scope that names
        /// none.
        public func covers(categoryPath: [ListingCategory.ID], regionCode: String?) -> Bool {
            let coversCategory = categoryIDs.isEmpty || categoryPath.contains(where: categoryIDs.contains)
            let coversRegion = regionCodes.isEmpty || regionCode.map(regionCodes.contains) ?? false
            return coversCategory && coversRegion
        }
    }

    /// Where an allowance came from.
    public enum Source: Sendable, Hashable, Codable {
        /// Given by the marketplace for free.
        case free
        /// Bought as a package.
        case package(ListingPackage.ID)
    }
}
