import SwiftUI

/// What a chip group chooses: several, up to a limit, or one.
enum ChipGroupSelection {
    /// Several options, up to `limit` where there is one.
    case multiple(Binding<Set<String>>, limit: Int?)
    /// One option, or none.
    case single(Binding<String?>)

    /// What happened to a tap on an option.
    enum Outcome: Equatable {
        /// The option was chosen or cleared.
        case changed
        /// Nothing changed: it was already as asked.
        case unchanged
        /// The option wasn't chosen: `limit` are already.
        case refused(limit: Int)
    }

    /// The identifiers chosen now.
    var chosen: Set<String> {
        switch self {
        case .multiple(let set, _): set.wrappedValue
        case .single(let one): one.wrappedValue.map { [$0] } ?? []
        }
    }

    /// How many may be chosen at most; nil for any number, or where one is chosen.
    var limit: Int? {
        if case .multiple(_, let limit) = self { limit.map { max($0, 0) } } else { nil }
    }

    /// Chooses the option `id` of `options`, at `index`, or clears it, as `isOn` says, by the one rule for choosing
    /// among options (``FilterFacet/Option/chosen(afterToggling:in:options:allowsMultiple:)``): refused past the limit.
    /// Writes what a person did, or the refusal, to `events`.
    @discardableResult
    func set(
        _ id: String,
        isOn: Bool,
        options: [FilterFacet.Option],
        events: ChipGroupEvents,
        index: Int
    ) -> Outcome {
        let before = chosen
        guard before.contains(id) != isOn,
              let after = FilterFacet.Option.chosen(
                  afterToggling: id,
                  in: before,
                  options: options,
                  allowsMultiple: allowsMultiple
              )
        else { return .unchanged }
        if let limit, after.count > before.count, after.count > limit {
            events.limitReached(limit)
            return .refused(limit: limit)
        }
        events.toggled(index: index, isOn: isOn)
        switch self {
        case .multiple(let set, _): set.wrappedValue = after
        case .single(let one): one.wrappedValue = after.first
        }
        return .changed
    }

    /// Whether several options may be chosen.
    var allowsMultiple: Bool {
        if case .multiple = self { true } else { false }
    }
}
