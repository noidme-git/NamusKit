import SwiftUI

/// What a cart row does while a person chooses among an order's lines, such as the ones to return or to cancel.
extension CartRowLook {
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
