import SwiftUI

/// One of the app's ``MenuAction``s as a menu draws it: a button with the item's role, its title, and its symbol beside
/// the title where it has one. `run` is what choosing it does, so the component around it writes the choice to its log
/// before the item runs. The one place an app's menu item is drawn, so every component's menu, and every row that
/// shows the items as buttons in its own style, shows them alike.
///
/// - Used by: ``AddressCard``, ``CartRow``, ``GeneratedAnswerCard``'s ratings in words and ``VoiceSearchOverlay``'s
///   languages.
struct MenuActionButton: View {
    /// The app's item.
    let item: MenuAction
    /// What choosing it does: the component's own step, which runs the item.
    let run: @MainActor () -> Void

    var body: some View {
        Button(role: item.role, action: run) {
            if let systemImage = item.systemImage {
                Label {
                    item.title
                } icon: {
                    Image(systemName: systemImage)
                }
            } else {
                item.title
            }
        }
    }
}
