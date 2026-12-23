import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

extension FilterFacet {
    /// The facet that filters results by `attribute`, titled by its name as the backend gives it; nil for an attribute
    /// that isn't offered as a filter (``ListingAttribute/Uses-swift.struct/filter`` or
    /// ``ListingAttribute/Uses-swift.struct/quickFilter``), for text and dates, and where there's nothing to choose.
    ///
    /// - **A choice:** options, any number of them, as a query asks for any of them; searched, and indexed by their
    ///   groups, where the attribute is searchable.
    /// - **A number:** a range over `bounds`, filled in from the attribute's own, in its steps, written as its measure
    ///   says (``NumberFormat/init(_:)``).
    /// - **Money:** a range over `bounds`, filled in from the attribute's own, written in `currencyCode`.
    /// - **A flag:** a toggle.
    ///
    /// A range needs both ends, from `bounds` or the attribute, and a span between them; a choice needs options, from
    /// `options` or the attribute's listed ones.
    ///
    /// ```swift
    /// let facets = schema.attributes.compactMap { attribute in
    ///     FilterFacet(
    ///         attribute,
    ///         counts: results.optionCounts[attribute.key] ?? [:],
    ///         bounds: results.valueBounds[attribute.key],
    ///         currencyCode: currencyCode
    ///     )
    /// }
    /// ```
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - attribute: The attribute.
    ///   - options: The options to offer, for an attribute whose options load; nil for the attribute's listed ones.
    ///   - counts: How many results have each option, by the option's identifier, as ``ListingResults`` gives them;
    ///     an option with none shows no count.
    ///   - bounds: The span of values among the results, as ``ListingResults/valueBounds`` gives it; an open end is
    ///     the attribute's own.
    ///   - currencyCode: The currency money is shown in, an ISO 4217 code.
    public init?(
        _ attribute: ListingAttribute,
        options: [ListingAttribute.Option]? = nil,
        counts: [String: Int] = [:],
        bounds: ListingQuery.Bounds? = nil,
        currencyCode: String
    ) {
        guard !attribute.uses.isDisjoint(with: [.filter, .quickFilter]) else { return nil }
        let kind: Kind
        switch attribute.kind {
        case .choice(let choice):
            var listed: [ListingAttribute.Option]?
            if case .listed(let options) = choice.options {
                listed = options
            }
            guard let offered = options ?? listed, !offered.isEmpty else { return nil }
            kind = .options(
                offered.map { Option($0, count: counts[$0.id]) },
                allowsMultiple: true,
                isSearchable: choice.isSearchable
            )
        case .number(let range, let step, let measure):
            guard let span = Self.span(bounds, within: range) else { return nil }
            kind = .range(span, step: step, format: NumberFormat(measure))
        case .money(let range, _):
            guard let span = Self.span(bounds, within: range) else { return nil }
            kind = .range(span, format: .currency(code: currencyCode))
        case .flag:
            kind = .toggle
        case .text, .date:
            return nil
        }
        self.init(id: Self.facetID(for: attribute.key), title: Text(verbatim: attribute.title), kind: kind)
    }

    /// The facet that filters results by their price, over `bounds`, in `currencyCode`: the one whose span
    /// ``ListingQuery/applying(_:from:)`` reads into a query's price.
    ///
    /// - Parameters:
    ///   - title: What it's called, in the app's words, such as "Price".
    ///   - bounds: The span of prices offered, such as the results' ``ListingResults/priceBounds``.
    ///   - step: The step people move the span in; nil for the currency's minor unit.
    ///   - currencyCode: The currency the prices are in, an ISO 4217 code.
    public static func price(
        _ title: Text,
        bounds: ClosedRange<Decimal>,
        step: Decimal? = nil,
        currencyCode: String
    ) -> FilterFacet {
        FilterFacet(id: priceID, title: title, kind: .range(bounds, step: step, format: .currency(code: currencyCode)))
    }

    /// The identifier of the facet that filters by the attribute `key`: "attribute:" and the key. The price facet's is
    /// "price".
    public static func facetID(for key: ListingAttribute.Key) -> String {
        attributePrefix + key.rawValue
    }

    /// The identifier of the facet that filters by price.
    static let priceID = "price"

    /// What starts the identifier of a facet that filters by an attribute.
    private static let attributePrefix = "attribute:"

    /// The attribute this facet filters by; nil for the price facet and an app's own.
    var attributeKey: ListingAttribute.Key? {
        guard id.hasPrefix(Self.attributePrefix) else { return nil }
        return ListingAttribute.Key(rawValue: String(id.dropFirst(Self.attributePrefix.count)))
    }

    /// The span of a range facet's whole, nil for any other.
    var rangeBounds: ClosedRange<Decimal>? {
        guard case .range(let bounds, _, _) = kind else { return nil }
        return bounds
    }

    /// The span from `bounds`, each open end filled in from `limits`; nil without both ends, or with nothing between
    /// them.
    private static func span(
        _ bounds: ListingQuery.Bounds?,
        within limits: ClosedRange<Decimal>?
    ) -> ClosedRange<Decimal>? {
        guard let lower = bounds?.lower ?? limits?.lowerBound, let upper = bounds?.upper ?? limits?.upperBound,
              lower < upper else { return nil }
        return lower...upper
    }
}

extension FilterFacet.Option {
    /// The option a facet offers for an attribute's `option`: its identifier, its name as the backend gives it, found
    /// in a searched list by its name and the backend's search terms, under its group with the group's index title.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - option: The attribute's option.
    ///   - count: How many results have it; nil to show no count.
    public init(_ option: ListingAttribute.Option, count: Int? = nil) {
        self.init(
            id: option.id,
            title: Text(verbatim: option.title),
            count: count,
            searchTerms: [option.title] + option.searchTerms,
            group: option.group.map { group in
                FilterFacet.OptionGroup(
                    Text(verbatim: group.title),
                    indexTitle: group.indexTitle.map { Text(verbatim: $0) }
                )
            }
        )
    }
}
