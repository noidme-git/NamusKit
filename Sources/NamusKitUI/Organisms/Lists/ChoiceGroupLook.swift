import SwiftUI

/// One of a choice group's options, as the kit's one rule for choosing among options sees it: a row stands alone
/// never, and can be chosen while the app gives no reason it can't.
struct ChoiceGroupOption<ID: Hashable>: ChoosableOption {
    let id: ID
    let isEnabled: Bool

    var isExclusive: Bool {
        false
    }
}

/// What a choice group's taps do, and what VoiceOver hears of it.
enum ChoiceGroupLook {
    /// What VoiceOver hears of the group: a container named by its title, whose rows keep their own elements.
    static func accessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// What a tap on the row for option `id`, at `index`, does: where one may be chosen, chooses it; where several,
    /// chooses or clears it; by the one rule for choosing among `options`. Writes what a person did to `events`.
    @discardableResult
    static func choose<ID: Hashable>(
        _ id: ID,
        at index: Int,
        selection: OptionSelection<ID>,
        options: [ChoiceGroupOption<ID>],
        events: ChoiceGroupEvents
    ) -> OptionSelection<ID>.Outcome {
        let isOn = !selection.allowsMultiple || !selection.chosen.contains(id)
        let outcome = selection.set(id, isOn: isOn, options: options)
        if outcome == .changed {
            if isOn {
                events.chosen(index: index)
            } else {
                events.cleared(index: index)
            }
        }
        return outcome
    }

    /// Which row VoiceOver moves into after a tap on the row for option `id` came to `outcome`: `id`, where the tap
    /// chose it and its row `opens` content under itself, so VoiceOver follows the person into it as it shows; nil
    /// where the tap chose nothing new, cleared the row, or chose one with nothing to open.
    static func reading<ID: Hashable>(
        _ id: ID,
        after outcome: OptionSelection<ID>.Outcome,
        opens: Bool,
        selection: OptionSelection<ID>
    ) -> ID? {
        outcome == .changed && opens && selection.chosen.contains(id) ? id : nil
    }
}
