import Foundation
import NamusKitListings
import NamusKitUI

extension ListingQuery {
    /// The query with what the person chose in `facets` in place of what it asked of them: the price from the price
    /// facet (``FilterFacet/price(_:bounds:step:currencyCode:)``), and each attribute's constraint from its facet
    /// (``FilterFacet/init(_:options:counts:bounds:currencyCode:)``).
    ///
    /// - A facet with nothing chosen asks nothing: its constraint goes.
    /// - Options chosen ask for any of them; a toggle that's on asks for the flag on.
    /// - A span leaves an end open where it reaches the facet's own end, so a listing beyond the values the results
    ///   showed still matches. A span over the whole facet asks nothing.
    /// - Constraints on attributes with no facet in `facets`, and the query's words, category, area and order, stay
    ///   as they are.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - selection: What the person chose.
    ///   - facets: The facets they chose in, as shown.
    public func applying(_ selection: FilterSelection, from facets: [FilterFacet]) -> ListingQuery {
        var query = self
        for facet in facets {
            let choice = selection.choice(for: facet)
            if facet.id == FilterFacet.priceID {
                query.price = choice.flatMap { $0.bounds(within: facet) }
            } else if let key = facet.attributeKey {
                query.constraints[key] = choice.flatMap { $0.constraint(within: facet) }
            }
        }
        return query
    }
}

extension FilterSelection {
    /// What `query` asks of `facets`, chosen in them, so the filters show the query a screen opens with, such as a
    /// saved search's. The reverse of ``NamusKitListings/ListingQuery/applying(_:from:)``: an open end of a span
    /// reaches the facet's end, and what a facet can't show, such as an option it doesn't offer, isn't chosen.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - query: The query.
    ///   - facets: The facets to choose in.
    public init(_ query: ListingQuery, facets: [FilterFacet]) {
        self.init()
        for facet in facets {
            let choice: Choice? = if facet.id == FilterFacet.priceID {
                query.price.flatMap { Choice($0, within: facet) }
            } else if let key = facet.attributeKey {
                query.constraints[key].flatMap { Choice($0, within: facet) }
            } else {
                nil
            }
            set(choice, for: facet)
        }
    }
}

extension FilterSelection.Choice {
    /// The choice a facet shows for a constraint; nil where the facet can't show it.
    fileprivate init?(_ constraint: ListingQuery.Constraint, within facet: FilterFacet) {
        switch (constraint, facet.kind) {
        case (.anyOf(let ids), .options):
            self = .options(ids)
        case (.between(let bounds), .range):
            guard let choice = Self(bounds, within: facet) else { return nil }
            self = choice
        case (.isOn, .toggle):
            self = .toggledOn
        default:
            return nil
        }
    }

    /// The span a range facet shows for `bounds`, an open end reaching the facet's own; nil for another kind of facet.
    fileprivate init?(_ bounds: ListingQuery.Bounds, within facet: FilterFacet) {
        guard let whole = facet.rangeBounds else { return nil }
        let lower = bounds.lower ?? whole.lowerBound
        let upper = bounds.upper ?? whole.upperBound
        guard lower <= upper else { return nil }
        self = .range(lower...upper)
    }

    /// The constraint this choice asks for in `facet`; nil for one that asks nothing.
    fileprivate func constraint(within facet: FilterFacet) -> ListingQuery.Constraint? {
        switch self {
        case .options(let ids):
            ids.isEmpty ? nil : .anyOf(ids)
        case .range:
            bounds(within: facet).map(ListingQuery.Constraint.between)
        case .toggledOn:
            .isOn
        case .minimumRating:
            nil
        }
    }

    /// The bounds a span asks for in `facet`, open where it reaches the facet's end; nil for a span over the whole
    /// facet, or a choice that isn't a span.
    fileprivate func bounds(within facet: FilterFacet) -> ListingQuery.Bounds? {
        guard case .range(let span) = self, let whole = facet.rangeBounds else { return nil }
        let bounds = ListingQuery.Bounds(
            lower: span.lowerBound > whole.lowerBound ? span.lowerBound : nil,
            upper: span.upperBound < whole.upperBound ? span.upperBound : nil
        )
        return bounds.lower == nil && bounds.upper == nil ? nil : bounds
    }
}
