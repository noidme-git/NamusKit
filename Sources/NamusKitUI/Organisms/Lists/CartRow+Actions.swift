import SwiftUI

/// What the app's own actions on a line in the cart do, such as buying it now: each is a button of its own after the
/// row's, which VoiceOver and Voice Control reach by its title, and which the row writes by its place before it runs.
extension CartRowLook {
    /// What VoiceOver hears of the app's action `item`: its title, as a button, which Voice Control answers to.
    /// Activating it runs the action through the row, as a tap does, so it's written alike.
    static func actionAccessibility(_ item: MenuAction) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(item.title)),
            activation: ViewAccessibility.ActionValue(item.id),
            inputLabels: [.given(item.title)]
        )
    }

    /// Runs the app's action `id` among `actions` on the line `lineID`, written to `events` first by its place, the
    /// line's identifier redacted; nothing where the actions no longer hold it, so actions that changed never run one
    /// in place of another.
    @MainActor
    static func runAction(_ id: MenuAction.ID, in actions: [MenuAction], lineID: String, events: CartRowEvents) {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        events.actionTapped(index: index, id: lineID)
        actions[index].perform()
    }
}

/// The app's actions on a line in the cart, in the app's order: each one of its ``MenuAction``s drawn as its menus
/// draw them, in the text style, a destructive one in danger. They wrap with the row's other buttons.
struct CartRowActions: View {
    /// The app's actions.
    let actions: [MenuAction]
    /// What choosing one does: the row's step, which writes it, then runs it.
    let run: (MenuAction.ID) -> Void

    var body: some View {
        ForEach(actions) { item in
            MenuActionButton(item: item) {
                run(item.id)
            }
            .buttonStyle(TextButtonStyle())
            .viewAccessibility(CartRowLook.actionAccessibility(item)) { (id: MenuAction.ID) in
                run(id)
            }
        }
    }
}
