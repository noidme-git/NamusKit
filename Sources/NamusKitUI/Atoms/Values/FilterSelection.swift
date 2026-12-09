/// What a person chose in a set of ``FilterFacet``s: the filters applied to results, or their partner preferences.
///
/// The selection keeps only choices that fit their facet, so the app can run its query on it as it is: an option the
/// facet doesn't have is dropped, a range is kept inside its bounds, a rating on its scale, and a choice that narrows
/// nothing (no options, or the whole range) leaves the facet unfiltered, as does a toggle turned off. Facets are told
/// apart by their identifiers.
///
/// ```swift
/// var selection = FilterSelection()
/// selection.toggle("navy", in: colour)
/// selection.set(.range(500...2_000), for: price)
/// selection.choice(for: colour) // .options(["navy"])
/// selection.appliedCount        // 2
/// ```
public struct FilterSelection: Sendable, Hashable {
    /// The choice made in one facet.
    public enum Choice: Sendable, Hashable {
        /// The identifiers of the options chosen, in an options facet.
        case options(Set<String>)
        /// The span chosen, in a range facet.
        case range(ClosedRange<Double>)
        /// A toggle facet, turned on.
        case toggledOn
        /// The least rating chosen, in a rating facet.
        case minimumRating(Int)
    }

    private var choices: [String: Choice] = [:]

    /// Creates a selection with nothing chosen.
    public init() {}

    /// How many facets have a choice: the number a filter bar shows on its filter button.
    public var appliedCount: Int {
        choices.count
    }

    /// Whether nothing is chosen in any facet.
    public var isEmpty: Bool {
        choices.isEmpty
    }

    /// The choice made in `facet`, or nil when it's unfiltered.
    public func choice(for facet: FilterFacet) -> Choice? {
        choices[facet.id]
    }

    /// Makes `choice` the choice in `facet`, fitted to the facet, or clears the facet when `choice` is nil.
    ///
    /// The choice is fitted first: options the facet doesn't have are dropped, and in a facet that takes one option
    /// only the first of its options chosen is kept; a range is pulled inside the facet's bounds; a rating onto its
    /// scale. A choice that then changes nothing, or that is of another kind than the facet, clears the facet.
    ///
    /// - Parameters:
    ///   - choice: The choice to make, or nil to clear the facet.
    ///   - facet: The facet to make it in.
    public mutating func set(_ choice: Choice?, for facet: FilterFacet) {
        choices[facet.id] = choice.flatMap(facet.fitted)
    }

    /// Chooses the option `optionID` in `facet`, or unchooses it when it's chosen.
    ///
    /// In a facet that takes one option, choosing an option replaces the one chosen before. A disabled option can be
    /// unchosen but not chosen, and an option the facet doesn't have, or a facet without options, changes nothing.
    ///
    /// - Parameters:
    ///   - optionID: The identifier of one of the facet's options.
    ///   - facet: An options facet.
    /// - Returns: Whether the selection changed; false when the option is disabled, unknown, or the facet has no
    ///   options.
    @discardableResult
    public mutating func toggle(_ optionID: String, in facet: FilterFacet) -> Bool {
        guard case .options(let options, let allowsMultiple) = facet.kind,
              let option = options.first(where: { $0.id == optionID })
        else { return false }
        var chosen: Set<String> = if case .options(let ids) = choices[facet.id] { ids } else { [] }
        if chosen.contains(optionID) {
            chosen.remove(optionID)
        } else if !option.isEnabled {
            return false
        } else if allowsMultiple {
            chosen.insert(optionID)
        } else {
            chosen = [optionID]
        }
        choices[facet.id] = chosen.isEmpty ? nil : .options(chosen)
        return true
    }

    /// Clears every facet.
    public mutating func removeAll() {
        choices.removeAll()
    }
}

extension FilterFacet {
    /// `choice` fitted to this facet, or nil when it changes nothing here or is of another kind.
    fileprivate func fitted(_ choice: FilterSelection.Choice) -> FilterSelection.Choice? {
        switch (kind, choice) {
        case let (.options(options, allowsMultiple), .options(ids)):
            let known = options.map(\.id).filter(ids.contains)
            guard let first = known.first else { return nil }
            return .options(allowsMultiple ? Set(known) : [first])
        case let (.range(bounds, _, _), .range(span)):
            let lower = min(max(span.lowerBound, bounds.lowerBound), bounds.upperBound)
            let upper = max(min(span.upperBound, bounds.upperBound), lower)
            return lower == bounds.lowerBound && upper == bounds.upperBound ? nil : .range(lower...upper)
        case (.toggle, .toggledOn):
            return .toggledOn
        case let (.minimumRating(maximum), .minimumRating(rating)):
            return rating < 1 ? nil : .minimumRating(min(rating, max(maximum, 1)))
        default:
            return nil
        }
    }
}
