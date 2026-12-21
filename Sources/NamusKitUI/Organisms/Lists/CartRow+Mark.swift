import SwiftUI

/// What a cart row's checkbox does in the cart, where the app lets people choose lines, such as to buy some of them
/// now, while each line's stepper and buttons go on working. Choosing an order's lines, where the whole row is one
/// target, is a ``ChoiceGroup``'s.
extension CartRowLook {
    /// What activating the checkbox in the cart runs, as a tap does.
    enum MarkAction: Hashable, Sendable {
        /// Turn the checkbox over: choose the line, or unchoose it.
        case toggle
    }

    /// What VoiceOver hears of the checkbox in the cart: a toggle named by the line's `title`, selected while the line
    /// is chosen, the first of the row's controls, read after its words. Activating it runs ``MarkAction/toggle``, as a
    /// tap does, which turns over what the app holds when it runs. Voice Control answers to the title too.
    static func markAccessibility(title: Text, isSelected: Bool) -> ViewAccessibility {
        var accessibility = ViewAccessibility.toggle(isOn: isSelected, label: .words(.given(title)))
        accessibility.activation = ViewAccessibility.ActionValue(MarkAction.toggle)
        accessibility.sortPriority = 1
        return accessibility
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
    /// Whether the line is chosen: the app's, which a tap or VoiceOver's activation turns over.
    @Binding var isSelected: Bool
    /// The line's identifier, which the log writes redacted.
    let lineID: String
    /// What the row writes to.
    let events: CartRowEvents

    /// How many times a person turned it, which plays the haptic.
    @State private var turns = 0

    var body: some View {
        let accessibility = CartRowLook.markAccessibility(title: title, isSelected: isSelected)
        Button {
            toggle()
        } label: {
            SelectionMark(isSelected: isSelected, style: .multiple)
        }
        .buttonStyle(MarkButtonStyle())
        .viewAccessibility(accessibility) { (_: CartRowLook.MarkAction) in
            toggle()
        }
        .haptic(.selection, trigger: turns)
    }

    /// What a person's tap or activation does: chooses the line where the app holds it unchosen now, and unchooses it
    /// otherwise, written first.
    private func toggle() {
        turns += 1
        CartRowLook.choose(!isSelected, id: lineID, events: events, isSelected: $isSelected)
    }
}
