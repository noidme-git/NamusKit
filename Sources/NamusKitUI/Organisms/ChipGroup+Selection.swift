import SwiftUI

extension OptionSelection where ID == String {
    /// What a tap on a chip group's chip for option `id`, at `index`, does: chooses or clears it, as `isOn` says, by
    /// the one rule for choosing among `options`, and writes to `events` what a person did, or the refusal at the
    /// limit.
    @discardableResult
    func toggleChip(
        _ id: String,
        at index: Int,
        isOn: Bool,
        options: [FilterFacet.Option],
        events: ChipGroupEvents
    ) -> Outcome {
        let outcome = set(id, isOn: isOn, options: options)
        switch outcome {
        case .changed: events.toggled(index: index, isOn: isOn)
        case .refused(let limit): events.limitReached(limit)
        case .unchanged: break
        }
        return outcome
    }
}
