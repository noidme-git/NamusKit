import SwiftUI

/// An item of a component's menu, as the menu draws it: a button with the item's role, its title, its symbol beside the
/// title where it has one, and, for an item that can't be chosen now, the app's reason under the title, which a system
/// menu shows as the item's subtitle and VoiceOver reads after the title. `run` is what choosing it does, so the
/// component around it writes the choice to its log before the item runs. The one place a menu item is drawn, the
/// app's ``MenuAction``s and a bar's leading actions alike, so every component's menu, and every row that shows the
/// items as buttons in its own style, shows them alike.
///
/// - Used by: ``AddressCard``, ``ActionBar``, ``CartRow``, ``OrderRow``, ``OverflowMenu``, ``ProductCard``,
///   ``ProviderCard``, ``ThreadRow``'s menu, ``GeneratedAnswerCard``'s ratings in words, ``VoiceSearchOverlay``'s
///   languages and `previewMenu(isPresented:actions:)`'s actions.
struct MenuActionButton: View {
    private let title: Text
    private let systemImage: String?
    private let role: ButtonRole?
    private let reason: Text?
    /// What choosing it does: the component's own step, which runs the item.
    private let run: @MainActor () -> Void

    /// The app's `item`, which `run` runs.
    init(item: MenuAction, run: @escaping @MainActor () -> Void) {
        self.init(item.title, systemImage: item.systemImage, role: item.role, run: run)
    }

    /// An item titled `title`, with `systemImage` beside it where there's one, in `role`, and `reason` under it where
    /// it can't be chosen now; `run` is what choosing it does. The component disables an item with a reason.
    init(
        _ title: Text,
        systemImage: String?,
        role: ButtonRole?,
        reason: Text? = nil,
        run: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.reason = reason
        self.run = run
    }

    var body: some View {
        Button(role: role, action: run) {
            if let systemImage {
                Label {
                    words
                } icon: {
                    Image(systemName: systemImage)
                }
            } else {
                words
            }
        }
    }

    /// The title, with the reason after it as a second text, which a menu shows under the title as its subtitle.
    @ViewBuilder private var words: some View {
        title
        if let reason {
            reason
        }
    }

    /// What VoiceOver hears of the app's action `item` drawn as a button of its own, outside a system menu: its title,
    /// as a button, which Voice Control answers to. Activating it runs the action through the component, as a tap
    /// does, so it's written alike.
    nonisolated static func accessibility(_ item: MenuAction) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(item.title)),
            activation: ViewAccessibility.ActionValue(item.id),
            inputLabels: [.given(item.title)]
        )
    }
}
