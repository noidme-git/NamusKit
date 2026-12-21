import SwiftUI

/// What a cart row does while a person chooses lines: in the cart, with its checkbox, such as to buy some of them now,
/// or among an order's lines, such as the ones to return or to cancel.
extension CartRowLook {
    /// What VoiceOver hears of the checkbox in the cart: the line's `title`, as a toggle, selected while the line is
    /// chosen, the first of the row's controls, read after its words; activating it turns the line to the other, as
    /// a tap does. Voice Control answers to the title too.
    static func markAccessibility(title: Text, isSelected: Bool) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(title)),
            traits: isSelected ? [.isToggle, .isSelected] : .isToggle,
            activation: ViewAccessibility.ActionValue(!isSelected),
            sortPriority: 1
        )
    }

    /// `isSelected`, as a tap on the row or VoiceOver's activation changes it: each change a person makes is written
    /// to `events`, with the line's `id` redacted, before the app's binding takes it.
    static func choosing(_ isSelected: Binding<Bool>, id: String, events: CartRowEvents) -> Binding<Bool> {
        Binding {
            isSelected.wrappedValue
        } set: { isOn in
            choose(isOn, id: id, events: events, isSelected: isSelected)
        }
    }

    /// What choosing the line `id` does: writes whether it's chosen now, `isOn`, then sets `isSelected`.
    static func choose(_ isOn: Bool, id: String, events: CartRowEvents, isSelected: Binding<Bool>) {
        events.chosen(isOn: isOn, id: id)
        isSelected.wrappedValue = isOn
    }
}

/// The checkbox at a cart row's leading edge, where the app lets people choose the line in the cart: a toggle named by
/// the line's title, which takes taps over the minimum area and plays the theme's selection haptic for a person's own
/// taps, not for the app's changes, so choosing every line at once plays none for each.
struct CartRowMark: View {
    /// The line's title, which names the checkbox.
    let title: Text
    /// Whether the line is chosen.
    let isSelected: Bool
    /// What a tap, or VoiceOver's activation, does: chooses the line or unchooses it, as the value says.
    let choose: (Bool) -> Void

    /// How many times a person turned it, which plays the haptic.
    @State private var turns = 0

    var body: some View {
        Button {
            turn(to: !isSelected)
        } label: {
            SelectionMark(isSelected: isSelected, style: .multiple)
        }
        .buttonStyle(MarkButtonStyle())
        .viewAccessibility(CartRowLook.markAccessibility(title: title, isSelected: isSelected)) { (isOn: Bool) in
            turn(to: isOn)
        }
        .haptic(.selection, trigger: turns)
    }

    /// Chooses the line or unchooses it, as `isOn` says, for a person's tap or activation.
    private func turn(to isOn: Bool) {
        turns += 1
        choose(isOn)
    }
}
