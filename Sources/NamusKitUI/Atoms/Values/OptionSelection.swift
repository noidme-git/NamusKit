import SwiftUI

/// What the kit's one rule for choosing among options needs to know of an option: which it is, whether it can be
/// chosen now, and whether it stands alone, as "Any" or "None of these" does.
///
/// ``FilterFacet/Option`` is one, for filters, chip groups and a ``FormField``'s menu, and ``PeoplePicker/Person``
/// another; ``ChoiceGroup`` makes one of each of its rows.
protocol ChoosableOption {
    /// What tells the option from the others.
    associatedtype Identifier: Hashable

    /// The option's identifier.
    var id: Identifier { get }
    /// Whether it can be chosen now; one that can't can still be cleared.
    var isEnabled: Bool { get }
    /// Whether choosing it clears every other, and choosing any other clears it.
    var isExclusive: Bool { get }
}

extension FilterFacet.Option: ChoosableOption {}

extension ChoosableOption {
    /// The options chosen after toggling `optionID` in `chosen`: the one rule for choosing among options, which
    /// ``FilterSelection/toggleOption(_:in:)``, ``ChipGroup``, ``ChoiceGroup`` and a ``FormField``'s menu follow.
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
        afterToggling optionID: Identifier,
        in chosen: Set<Identifier>,
        options: [Self],
        allowsMultiple: Bool
    ) -> Set<Identifier>? {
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

/// What a view that chooses among options chooses into: several, up to a limit where there is one, or one.
///
/// The one place a tap on an option becomes a change of the app's selection, by the rule
/// ``ChoosableOption/chosen(afterToggling:in:options:allowsMultiple:)``: ``ChipGroup``, ``ChoiceGroup``,
/// ``OptionSearchList``, ``PeoplePicker`` and a ``FormField``'s menu choose through it, and write what it says
/// happened to their own logs.
enum OptionSelection<ID: Hashable> {
    /// Several options, up to `limit` where there is one.
    case multiple(Binding<Set<ID>>, limit: Int?)
    /// One option, or none.
    case single(Binding<ID?>)

    /// What happened to a tap on an option.
    enum Outcome: Equatable {
        /// The option was chosen or cleared.
        case changed
        /// Nothing changed: it was already as asked, or it can't be chosen now.
        case unchanged
        /// The option wasn't chosen: `limit` are already.
        case refused(limit: Int)
    }

    /// The identifiers chosen now.
    var chosen: Set<ID> {
        switch self {
        case .multiple(let set, _): set.wrappedValue
        case .single(let one): one.wrappedValue.map { [$0] } ?? []
        }
    }

    /// How many may be chosen at most; nil for any number, or where one is chosen.
    var limit: Int? {
        if case .multiple(_, let limit) = self { limit.map { max($0, 0) } } else { nil }
    }

    /// Whether several options may be chosen.
    var allowsMultiple: Bool {
        if case .multiple = self { true } else { false }
    }

    /// Chooses the option `id` of `options`, or clears it, as `isOn` says, by the one rule for choosing among options:
    /// refused past the limit, and unchanged for an option that can't be chosen now.
    @discardableResult
    func set<Option: ChoosableOption>(
        _ id: ID,
        isOn: Bool,
        options: [Option]
    ) -> Outcome where Option.Identifier == ID {
        let before = chosen
        guard before.contains(id) != isOn,
              let after = Option.chosen(afterToggling: id, in: before, options: options, allowsMultiple: allowsMultiple)
        else { return .unchanged }
        if let limit, after.count > before.count, after.count > limit {
            return .refused(limit: limit)
        }
        switch self {
        case .multiple(let set, _): set.wrappedValue = after
        case .single(let one): one.wrappedValue = after.first
        }
        return .changed
    }

    /// Clears every option chosen, as "Clear all" does, and returns how many were.
    @discardableResult
    func removeAll() -> Int {
        let count = chosen.count
        switch self {
        case .multiple(let set, _) where count > 0: set.wrappedValue = []
        case .single(let one) where count > 0: one.wrappedValue = nil
        default: break
        }
        return count
    }
}

extension OptionSelection.Outcome {
    /// Tells VoiceOver why a tap chose nothing, where it was refused at the limit: "You can choose up to 3", in
    /// `locale`, through `announcer`, the environment's unless a test puts its own. Any other outcome is heard on the
    /// option itself, as it's chosen or not.
    @MainActor
    func announce(in locale: Locale, through announcer: Announcer) {
        guard case .refused(let limit) = self else { return }
        var words = KitWords.choiceLimit(limit)
        words.locale = locale
        announcer.announce(String(localized: words))
    }
}
