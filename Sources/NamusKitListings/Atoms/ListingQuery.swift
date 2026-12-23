import Foundation
import NamusKitPlaces

/// What a person searches the listings for: words, a category, values of its attributes, a price, an area, and the
/// order of the results.
///
/// Its words, area and prices are the person's, so it's personal data: code that logs never writes them.
///
/// ```swift
/// ListingQuery(
///     text: "road bike",
///     categoryID: bicycles,
///     constraints: [frameSize: .between(.init(lower: 52, upper: 56))],
///     price: .init(upper: 600),
///     sort: .priceLowToHigh
/// )
/// ```
public struct ListingQuery: Sendable, Hashable, Codable {
    /// The words searched for; empty for any.
    public var text: String
    /// The category searched, with the ones under it; nil for every category.
    public var categoryID: ListingCategory.ID?
    /// The values the listings' attributes must have, by attribute.
    public var constraints: [ListingAttribute.Key: Constraint]
    /// The prices searched; nil for any.
    public var price: Bounds?
    /// Where the listings are; nil for anywhere.
    public var area: Area?
    /// The order of the results.
    public var sort: Sort

    /// Creates a query.
    ///
    /// - Parameters:
    ///   - text: The words searched for; empty for any.
    ///   - categoryID: The category searched; nil for every category.
    ///   - constraints: The values the listings' attributes must have.
    ///   - price: The prices searched; nil for any.
    ///   - area: Where the listings are; nil for anywhere.
    ///   - sort: The order of the results; most relevant first by default.
    public init(
        text: String = "",
        categoryID: ListingCategory.ID? = nil,
        constraints: [ListingAttribute.Key: Constraint] = [:],
        price: Bounds? = nil,
        area: Area? = nil,
        sort: Sort = .relevance
    ) {
        self.text = text
        self.categoryID = categoryID
        self.constraints = constraints
        self.price = price
        self.area = area
        self.sort = sort
    }

    /// The values an attribute must have.
    public enum Constraint: Sendable, Hashable, Codable {
        /// Any of these options chosen.
        case anyOf(Set<String>)
        /// A number or amount within these bounds.
        case between(Bounds)
        /// The flag on.
        case isOn
    }

    /// A span of numbers or amounts, open at either end.
    public struct Bounds: Sendable, Hashable, Codable {
        /// The lowest, included; nil for no lowest.
        public var lower: Decimal?
        /// The highest, included; nil for no highest.
        public var upper: Decimal?

        /// Creates a span.
        ///
        /// - Parameters:
        ///   - lower: The lowest, included; nil for no lowest.
        ///   - upper: The highest, included; nil for no highest.
        public init(lower: Decimal? = nil, upper: Decimal? = nil) {
            self.lower = lower
            self.upper = upper
        }

        /// Whether `value` is within the span, both ends included.
        public func contains(_ value: Decimal) -> Bool {
            if let lower, value < lower { return false }
            if let upper, upper < value { return false }
            return true
        }
    }

    /// Where listings are searched for.
    public enum Area: Sendable, Hashable, Codable {
        /// Within `radius` of a point.
        case around(Coordinate, radius: Distance)
        /// In one of the backend's regions.
        case region(String)
    }

    /// The order of the results.
    public enum Sort: Sendable, Hashable, Codable {
        /// The best matches first, as the backend judges them.
        case relevance
        /// The latest listed first.
        case newest
        /// The lowest price first.
        case priceLowToHigh
        /// The highest price first.
        case priceHighToLow
        /// The nearest first.
        case nearest
        /// An order the backend offers, by its own name for it.
        case custom(String)
    }
}
