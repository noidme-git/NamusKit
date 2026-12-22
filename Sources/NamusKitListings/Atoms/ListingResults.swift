import Foundation

/// A page of listings a search found, where the next page starts, and the counts and spans a screen's filters show.
public struct ListingResults: Sendable, Hashable {
    /// The listings on this page, in the query's order.
    public var listings: [Listing]
    /// The backend's mark for the next page; nil on the last.
    public var nextPage: String?
    /// How many listings match in all; nil when the backend doesn't say.
    public var totalCount: Int?
    /// How many matching listings have each option, by attribute and option, for the filters to show.
    public var optionCounts: [ListingAttribute.Key: [String: Int]]
    /// The lowest and highest values of each number attribute among the matches, for the filters' ranges.
    public var valueBounds: [ListingAttribute.Key: ListingQuery.Bounds]
    /// The lowest and highest prices among the matches; nil when the backend doesn't say.
    public var priceBounds: ListingQuery.Bounds?

    /// Creates a page of results.
    ///
    /// - Parameters:
    ///   - listings: The listings on it.
    ///   - nextPage: The backend's mark for the next page; nil on the last.
    ///   - totalCount: How many match in all; nil when unknown.
    ///   - optionCounts: How many matches have each option, by attribute.
    ///   - valueBounds: The span of each number attribute among the matches.
    ///   - priceBounds: The span of prices among the matches; nil when unknown.
    public init(
        listings: [Listing],
        nextPage: String? = nil,
        totalCount: Int? = nil,
        optionCounts: [ListingAttribute.Key: [String: Int]] = [:],
        valueBounds: [ListingAttribute.Key: ListingQuery.Bounds] = [:],
        priceBounds: ListingQuery.Bounds? = nil
    ) {
        self.listings = listings
        self.nextPage = nextPage
        self.totalCount = totalCount
        self.optionCounts = optionCounts
        self.valueBounds = valueBounds
        self.priceBounds = priceBounds
    }
}
