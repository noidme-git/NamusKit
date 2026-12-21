import SwiftUI

/// One of the app's ``MenuAction``s as a menu, or a row of buttons, draws it: a button with the item's role, its title,
/// and its symbol beside the title where it has one, in whatever button style is around it. `run` is what choosing it
/// does, so the component around it writes the choice to its log before the item runs. The one place an app's item is
/// drawn, so every component shows them alike.
///
/// - Used by: ``AddressCard``, in its menu, and ``ProviderCard``, as its buttons.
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
