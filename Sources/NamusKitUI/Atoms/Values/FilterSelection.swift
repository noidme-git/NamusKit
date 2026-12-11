import Foundation

/// What a person chose in a set of ``FilterFacet``s: the filters applied to results, or their partner preferences.
///
/// The selection keeps only choices that fit their facet, so the app can run its query on it as it is: an option the
/// facet doesn't have is dropped, an option that stands alone (``FilterFacet/Option/isExclusive``) is never chosen with
/// others, a range is kept inside its bounds and on its steps, a rating on its scale, and a choice that narrows nothing
/// (no options, or the whole range) leaves the facet unfiltered, as does a toggle turned off. Facets are told apart by
/// their identifiers. Choices are fitted when they're made, and again with ``fit(to:)`` whenever the app's facets
/// change, such as when new results come in.
///
/// ```swift
/// var selection = FilterSelection()
/// selection.toggleOption("navy", in: colour)
/// selection.set(.range(500...2_000), for: price)
/// selection.set(.toggledOn, for: payOnDelivery)
/// selection.choice(for: colour) // .options(["navy"])
/// selection.appliedCount        // 3
/// selection.fit(to: facets)     // after the results, and their facets, change
/// ```
public struct FilterSelection: Sendable, Hashable {
    /// The choice made in one facet.
    public enum Choice: Sendable, Hashable {
        /// The identifiers of the options chosen, in an options facet.
        case options(Set<String>)
        /// The span chosen, in a range facet, in the facet's own numbers: for money, the currency's main unit.
        case range(ClosedRange<Decimal>)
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
    /// The choice is fitted first: options the facet doesn't have are dropped, and the first of the facet's options
    /// chosen, in the facet's order, decides what else is kept: in a facet that takes one option, or when that first
    /// option stands alone (``FilterFacet/Option/isExclusive``), only it; otherwise every option chosen but those that
    /// stand alone. A range is pulled inside the facet's bounds and onto its steps; a rating onto its scale. A choice
    /// that then changes nothing, or that is of another kind than the facet, clears the facet. Options that are
    /// disabled are kept: this is how the app restores a selection it saved, and only a person's
    /// ``toggleOption(_:in:)`` refuses them. A toggle facet is turned on with ``Choice/toggledOn`` and off with nil.
    ///
    /// - Parameters:
    ///   - choice: The choice to make, or nil to clear the facet.
    ///   - facet: The facet to make it in.
    public mutating func set(_ choice: Choice?, for facet: FilterFacet) {
        choices[facet.id] = choice.flatMap(facet.fitted)
    }

    /// Chooses the option `optionID` in `facet`, or unchooses it when it's chosen: a person tapping an option.
    ///
    /// In a facet that takes one option, choosing an option replaces the one chosen before. In a facet that takes
    /// several, choosing an option that stands alone (``FilterFacet/Option/isExclusive``), such as "Doesn't matter",
    /// replaces every option chosen before, and choosing any other option unchooses those that stand alone. A disabled
    /// option can be unchosen but not chosen, and an option the facet doesn't have, or a facet without options,
    /// changes nothing. The options left chosen are fitted to the facet as ``set(_:for:)`` fits them, so options the
    /// facet no longer has are dropped, and a facet that now takes one option keeps only the first of them in its
    /// order. A toggle facet has no options: turn it on and off with ``set(_:for:)``.
    ///
    /// - Parameters:
    ///   - optionID: The identifier of one of the facet's options.
    ///   - facet: An options facet.
    /// - Returns: Whether the selection changed; false when the option is disabled, unknown, or the facet has no
    ///   options.
    @discardableResult
    public mutating func toggleOption(_ optionID: String, in facet: FilterFacet) -> Bool {
        guard case .options(let options, let allowsMultiple, _) = facet.kind else { return false }
        var chosen: Set<String> = []
        if case .options(let ids) = choices[facet.id] {
            chosen = ids
        }
        guard let toggled = FilterFacet.Option.chosen(
            afterToggling: optionID,
            in: chosen,
            options: options,
            allowsMultiple: allowsMultiple
        ) else { return false }
        choices[facet.id] = facet.fitted(.options(toggled))
        return true
    }

    /// Fits every choice to `facets` as they are now: call it whenever the app's facets change.
    ///
    /// Each choice is fitted again as ``set(_:for:)`` fits it, so options a facet no longer has are dropped and a
    /// range follows new bounds; a facet that isn't in `facets` any more, or whose choice no longer fits it, is
    /// cleared and stops counting in ``appliedCount``.
    ///
    /// - Parameter facets: Every facet the app shows now.
    /// - Returns: Whether the selection changed.
    @discardableResult
    public mutating func fit(to facets: [FilterFacet]) -> Bool {
        let facetsByID = Dictionary(facets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var kept: [String: Choice] = [:]
        for (id, choice) in choices {
            kept[id] = facetsByID[id].flatMap { $0.fitted(choice) }
        }
        guard kept != choices else { return false }
        choices = kept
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
        case let (.options(options, allowsMultiple, _), .options(ids)):
            let known = options.filter { ids.contains($0.id) }
            guard let first = known.first else { return nil }
            guard allowsMultiple, !first.isExclusive else { return .options([first.id]) }
            return .options(Set(known.filter { !$0.isExclusive }.map(\.id)))
        case let (.range(bounds, step, _), .range(span)):
            let lower = Self.fitted(span.lowerBound, into: bounds, step: step)
            let upper = max(Self.fitted(span.upperBound, into: bounds, step: step), lower)
            return lower == bounds.lowerBound && upper == bounds.upperBound ? nil : .range(lower...upper)
        case (.toggle, .toggledOn):
            return .toggledOn
        case let (.minimumRating(maximum), .minimumRating(rating)):
            return rating < 1 ? nil : .minimumRating(min(rating, max(maximum, 1)))
        default:
            return nil
        }
    }

    /// `value` pulled inside `bounds` and onto the nearest step: a whole number of `step`s from the lower bound, or the
    /// upper bound itself, which a span can always reach even when the steps don't land on it.
    private static func fitted(_ value: Decimal, into bounds: ClosedRange<Decimal>, step: Decimal?) -> Decimal {
        let clamped = min(max(value, bounds.lowerBound), bounds.upperBound)
        guard let step, step > 0 else { return clamped }
        var steps = (clamped - bounds.lowerBound) / step
        var wholeSteps = Decimal()
        NSDecimalRound(&wholeSteps, &steps, 0, .plain)
        let onStep = bounds.lowerBound + wholeSteps * step
        let isNearerTheEnd = onStep > bounds.upperBound || bounds.upperBound - clamped < abs(clamped - onStep)
        return isNearerTheEnd ? bounds.upperBound : onStep
    }
}

extension FilterFacet.Option {
    /// The options chosen after toggling `optionID` in `chosen`: the one rule for choosing among options, which
    /// ``FilterSelection/toggleOption(_:in:)`` and the views that choose options follow.
    ///
    /// A chosen option is unchosen. Choosing one where only one may be chosen, or one that stands alone, replaces every
    /// option chosen before, and choosing any other unchooses those that stand alone. A disabled option can be
    /// unchosen but not chosen.
    ///
    /// - Parameters:
    ///   - optionID: The identifier of one of `options`.
    ///   - chosen: The identifiers chosen before.
    ///   - options: Every option there is.
    ///   - allowsMultiple: Whether several may be chosen.
    /// - Returns: The identifiers chosen after; nil when nothing changes, as for an unknown or disabled option.
    static func chosen(
        afterToggling optionID: String,
        in chosen: Set<String>,
        options: [FilterFacet.Option],
        allowsMultiple: Bool
    ) -> Set<String>? {
        guard let option = options.first(where: { $0.id == optionID }) else { return nil }
        var chosen = chosen
        if chosen.contains(optionID) {
            chosen.remove(optionID)
        } else if !option.isEnabled {
            return nil
        } else if allowsMultiple, !option.isExclusive {
            chosen.subtract(options.filter(\.isExclusive).map(\.id))
            chosen.insert(optionID)
        } else {
            chosen = [optionID]
        }
        return chosen
    }
}
