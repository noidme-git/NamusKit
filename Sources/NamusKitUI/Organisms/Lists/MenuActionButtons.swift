import SwiftUI

/// The app's own actions on a row, in the app's order, such as buying a line again or tracking an order: each of its
/// ``MenuAction``s drawn as its menus draw it, in the text style, a destructive one in danger, and a button of its own
/// that VoiceOver and Voice Control reach by its title. Choosing one, by a tap or by VoiceOver, runs `run`, the row's
/// own step, which writes the choice by its place before the action runs. They wrap with the row's other buttons.
///
/// The one place a row's actions are drawn and read, so every row that offers them as buttons offers them alike.
///
/// - Used by: ``CartRow`` and ``OrderRow``.
struct MenuActionButtons: View {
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
            .viewAccessibility(Self.accessibility(item)) { (id: MenuAction.ID) in
                run(id)
            }
        }
    }

    /// What VoiceOver hears of the app's action `item`: its title, as a button, which Voice Control answers to.
    /// Activating it runs the action through the row, as a tap does, so it's written alike.
    nonisolated static func accessibility(_ item: MenuAction) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(item.title)),
            activation: ViewAccessibility.ActionValue(item.id),
            inputLabels: [.given(item.title)]
        )
    }
}
