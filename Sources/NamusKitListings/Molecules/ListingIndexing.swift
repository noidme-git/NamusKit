import Foundation
import NamusKitPlaces

/// How listings are indexed for a backend that narrows a search by exact values, such as a relay's tags: a listing's
/// topics, which are its category and every one above it, and its price's labels, the bands its price reaches in the
/// marketplace's currency.
///
/// A search sends one topic, its category's, and finds the listings in that category and every one under it. A
/// search by price sends the labels of the bands its span reaches, when there are few enough, and the device then
/// checks each listing exactly with ``ListingQuery/matches(_:in:currencyCode:locale:areaTolerance:)``: a listing the
/// matcher finds by price always shares a label with the search's.
///
/// ```swift
/// let indexing = ListingIndexing(currencyCode: "EUR", priceBands: catalogue.priceBands)
/// let topics = indexing.topics(for: listing.categoryID, in: tree)       // ["vehicles", "cars"]
/// let labels = indexing.labels(for: listing.content.pricing)            // ["price:EUR:5000"]
/// let narrowing = indexing.labels(overlapping: query.price ?? .init())  // nil: don't narrow by price
/// let asked = indexing.narrowing(of: query)                              // what a backend is asked for
/// ```
///
/// The bands are the catalogue's, which knows the marketplace's prices; with no catalogue, the standard bands
/// stand in. It's pure value code, so it doesn't log.
public struct ListingIndexing: Sendable, Hashable {
    /// The bands' floors used when there's no catalogue: 0, then 1, 2 and 5 times each power of ten from 1 to
    /// 10,000,000, then 100,000,000.
    public static let standardPriceBands: [Decimal] = [0]
        + (0...7).flatMap { power in [1, 2, 5].map { Decimal($0) * pow(Decimal(10), power) } }
        + [pow(Decimal(10), 8)]

    /// The floors of the price bands, ascending and each once: a band holds the prices from its floor up to the next
    /// floor, that floor left out, and the last band every price from its floor up. Empty for no price labels.
    public let priceBands: [Decimal]
    /// The marketplace's currency, as an ISO 4217 code such as "EUR": only prices in it have labels.
    public let currencyCode: String
    /// The most labels a search is narrowed by; a span that reaches more bands isn't narrowed.
    public let maximumLabels: Int

    /// Creates the indexing of a marketplace.
    ///
    /// - Parameters:
    ///   - currencyCode: The marketplace's currency, as an ISO 4217 code such as "EUR".
    ///   - priceBands: The floors of the catalogue's price bands, in any order; nil when there's no catalogue, for
    ///     ``standardPriceBands``; empty for no price labels.
    ///   - maximumLabels: The most labels a search is narrowed by; 12 by default.
    public init(currencyCode: String, priceBands: [Decimal]? = nil, maximumLabels: Int = 12) {
        self.currencyCode = currencyCode
        var floors: [Decimal] = []
        for floor in (priceBands ?? Self.standardPriceBands).filter({ !$0.isNaN }).sorted() where floor != floors.last {
            floors.append(floor)
        }
        self.priceBands = floors
        self.maximumLabels = maximumLabels
    }

    // MARK: Topics

    /// The topic of the category `category`: its identifier's text, when that's a slug of 1 to 64 lowercase ASCII
    /// letters, digits and hyphens; nil when it isn't, so the category can't be a topic.
    public func topic(for category: ListingCategory.ID) -> String? {
        let text = category.rawValue
        guard (1...64).contains(text.utf8.count), text.utf8.allSatisfy(Self.isSlugByte) else { return nil }
        return text
    }

    /// The topics of a listing in the category `category`: that category and every one above it in `tree`, from the
    /// top down. Nil when `tree` has no such category, or one of them isn't a slug, so the listing can't be indexed.
    public func topics(for category: ListingCategory.ID, in tree: CategoryTree) -> [String]? {
        let path = tree.path(to: category)
        let topics = path.compactMap { topic(for: $0.id) }
        guard !path.isEmpty, topics.count == path.count else { return nil }
        return topics
    }

    // MARK: Price labels

    /// The labels of a listing's price: one for each band the price, or its range, reaches, lowest first, each
    /// "price:", the currency, ":" and the band's floor, as "price:EUR:5000". None for no price, a price in another
    /// currency, or one below the lowest band.
    public func labels(for pricing: Listing.Pricing?) -> [String] {
        guard let pricing, pricing.currencyCode == currencyCode, let lowestFloor = priceBands.first else { return [] }
        let ends = [pricing.amount, pricing.upperAmount ?? pricing.amount]
        guard let lowest = ends.min(), let highest = ends.max(),
              let bands = bands(from: max(lowest, lowestFloor), to: highest) else { return [] }
        return bands.map(label)
    }

    /// The labels a search for prices within `bounds` is narrowed by: those of every band the span reaches, lowest
    /// first, its upper end included. An open lower end starts at zero, since a price is never below it.
    ///
    /// Nil, so the search isn't narrowed by price, when the span is open at both ends, reaches below the lowest
    /// band, holds no price, or reaches more than ``maximumLabels`` bands.
    public func labels(overlapping bounds: ListingQuery.Bounds) -> [String]? {
        guard bounds.lower != nil || bounds.upper != nil,
              let lowestFloor = priceBands.first, let highestFloor = priceBands.last else {
            return nil
        }
        let lower = bounds.lower ?? 0
        guard lower >= lowestFloor, let bands = bands(from: lower, to: bounds.upper ?? max(lower, highestFloor)),
              bands.count <= maximumLabels else {
            return nil
        }
        return bands.map(label)
    }

    // MARK: Narrowing a search

    /// What a search for `query` asks a backend that matches exact values for: its category's topic, when it has a
    /// category whose identifier can be one (``topic(for:)``), and the labels of the bands its prices reach, when it
    /// has prices that reach few enough (``labels(overlapping:)``). Each is empty when the search isn't narrowed by it.
    ///
    /// A search reading pages and a saved search's watch both ask for it, so a watch alerts for listings the search
    /// finds; the device then checks each listing exactly.
    public func narrowing(of query: ListingQuery) -> AreaPostQuery {
        AreaPostQuery(
            topics: query.categoryID.flatMap(topic(for:)).map { [$0] } ?? [],
            labels: query.price.flatMap(labels(overlapping:)).map(Set.init) ?? []
        )
    }

    // MARK: Helpers

    /// The places in ``priceBands`` of the bands that hold prices from `lowest` to `highest`, both included; nil when
    /// there are none, as when `highest` is below `lowest` or below the lowest band.
    private func bands(from lowest: Decimal, to highest: Decimal) -> ClosedRange<Int>? {
        guard lowest <= highest, let start = priceBands.lastIndex(where: { $0 <= lowest }),
              let end = priceBands.lastIndex(where: { $0 <= highest }) else {
            return nil
        }
        return start...end
    }

    /// The label of the band at `index` in ``priceBands``.
    private func label(_ index: Int) -> String {
        "price:\(currencyCode):\(priceBands[index])"
    }

    /// Whether a byte may be in a slug: a lowercase ASCII letter, a digit or a hyphen.
    private static func isSlugByte(_ byte: UInt8) -> Bool {
        (0x61...0x7A).contains(byte) || (0x30...0x39).contains(byte) || byte == 0x2D
    }
}
