import Foundation

/// Which of a person's allowances something metered would use, before they try: so a screen can show what's left, or
/// that none is, before the person posts a listing or places one.
///
/// The backend stays the authority: it counts each use and refuses one over the limit with
/// ``ListingsError/allowanceNeeded(_:)``. The ledger only reads the allowances the backend last gave, with the uses
/// that changes still on their way will take.
///
/// It chooses like this:
///
/// 1. With no allowance for the purpose at all, the marketplace doesn't meter it: ``Choice/notRequired``.
/// 2. Otherwise it keeps the allowances valid at the date whose scope covers the category and region. Any without a
///    limit is ``Choice/unlimited(_:)``; otherwise it's the first with a use left once the holds are taken off, in
///    the ledger's ``Order``.
/// 3. With none left, it's ``Choice/exhausted(renewalDate:)``, with the earliest renewal among those that cover.
///
/// ```swift
/// let ledger = AllowanceLedger(allowances)
/// switch ledger.choice(for: .listings, categoryPath: path, regionCode: region, at: now) {
/// case .exhausted(let renewalDate): showNoneLeft(until: renewalDate)
/// default: showPostButton()
/// }
/// ```
///
/// Pure value code: it doesn't log.
public struct AllowanceLedger: Sendable, Hashable {
    /// The order a ledger takes allowances with uses left in.
    public enum Order: Sendable, Hashable, CaseIterable {
        /// The one that ends first, those that don't end last, then a free one before a bought one.
        case endingSoonest
        /// A free one before a bought one, then the one that ends first.
        case freeFirst
    }

    /// What a person would use for something metered.
    public enum Choice: Sendable, Hashable {
        /// Nothing: the marketplace doesn't meter it.
        case notRequired
        /// This allowance, which has no limit.
        case unlimited(Allowance.ID)
        /// This allowance, with `remaining` uses left once the holds are taken off.
        case available(Allowance.ID, remaining: Int)
        /// None: every allowance that covers it is used up or over. The first of them renews at `renewalDate`; nil
        /// when none renews.
        case exhausted(renewalDate: Date?)
    }

    /// The person's allowances, as the backend last gave them.
    public var allowances: [Allowance]
    /// The order allowances with uses left are taken in.
    public var order: Order

    /// Creates a ledger.
    ///
    /// - Parameters:
    ///   - allowances: The person's allowances, as the backend last gave them.
    ///   - order: The order allowances with uses left are taken in; the one that ends first by default.
    public init(_ allowances: [Allowance], order: Order = .endingSoonest) {
        self.allowances = allowances
        self.order = order
    }

    /// What a person would use for `purpose`, for a listing in the category at the end of `categoryPath`, a path
    /// from the top of the tree, in the region `regionCode`, at `date`.
    ///
    /// - Parameters:
    ///   - purpose: What's metered.
    ///   - categoryPath: The listing's category and those above it, from the top of the tree.
    ///   - regionCode: The listing's region, in the backend's codes; nil when it's in none the backend knows.
    ///   - date: When it would be used.
    ///   - holds: The uses changes still on their way will take, by allowance.
    public func choice(
        for purpose: Allowance.Purpose,
        categoryPath: [ListingCategory.ID],
        regionCode: String?,
        at date: Date,
        holds: [Allowance.ID: Int] = [:]
    ) -> Choice {
        let forPurpose = allowances.filter { $0.purpose == purpose }
        guard forPurpose.isEmpty == false else { return .notRequired }
        let covering = forPurpose.filter { allowance in
            allowance.isValid(at: date) && allowance.scope.covers(categoryPath: categoryPath, regionCode: regionCode)
        }
        let ordered = ordered(covering)
        if let unlimited = ordered.first(where: { $0.granted == nil }) {
            return .unlimited(unlimited.id)
        }
        for allowance in ordered {
            let left = (allowance.remaining ?? 0) - holds[allowance.id, default: 0]
            if left > 0 {
                return .available(allowance.id, remaining: left)
            }
        }
        return .exhausted(renewalDate: covering.compactMap(\.renewalDate).min())
    }

    /// `allowances` in the ledger's order, keeping the given order between equals.
    private func ordered(_ allowances: [Allowance]) -> [Allowance] {
        allowances.enumerated().sorted { first, second in
            let byEnd = Self.compareEnds(first.element.endDate, second.element.endDate)
            let bySource = Self.compareSources(first.element.source, second.element.source)
            let decided = order == .endingSoonest ? byEnd ?? bySource : bySource ?? byEnd
            return decided ?? (first.offset < second.offset)
        }
        .map(\.element)
    }

    /// Whether an allowance ending at `first` comes before one ending at `second`, one that doesn't end last; nil
    /// when they end together.
    private static func compareEnds(_ first: Date?, _ second: Date?) -> Bool? {
        switch (first, second) {
        case (nil, nil): nil
        case (nil, _): false
        case (_, nil): true
        case (let first?, let second?): first == second ? nil : first < second
        }
    }

    /// Whether an allowance from `first` comes before one from `second`, a free one first; nil when both are free or
    /// both bought.
    private static func compareSources(_ first: Allowance.Source, _ second: Allowance.Source) -> Bool? {
        switch (first, second) {
        case (.free, .package): true
        case (.package, .free): false
        default: nil
        }
    }
}
