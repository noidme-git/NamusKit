import SwiftUI

/// A menu of more actions behind an ellipsis in a circle: the one place the kit draws that button, so every
/// component's menu of more actions looks, takes taps and shows focus alike.
///
/// The button takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring, a circle, under a
/// keyboard; it has no indicator of its own. Its symbol is decoration, as an ``Icon`` without a name is, so the button
/// has no name of its own: the component around it names it for VoiceOver and Voice Control, as ``ActionBar`` and
/// ``SafetyMenu`` do, or makes it part of an element that offers its items as actions, as ``AddressCard`` does. That
/// component writes what's chosen in it to its own log; the menu writes nothing.
///
/// - Made of: a system `Menu` whose label is an ``Icon`` in a ``MarkButtonStyle``.
/// - Used by: ``ActionBar``'s leading actions, ``AddressCard`` and ``SafetyMenu``.
struct OverflowMenu<Content: View>: View {
    private let content: Content

    /// A menu of what `content` builds, such as buttons.
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        Menu {
            content
        } label: {
            Icon(systemImage: OverflowMenuLook.symbol)
                .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(MarkButtonStyle(focusShape: SurfaceShape.circle))
        .menuIndicator(.hidden)
    }
}

/// What a menu of more actions shows on its button.
enum OverflowMenuLook {
    /// The symbol on the button: an ellipsis in a circle, as a menu of more actions shows.
    static let symbol = "ellipsis.circle"
}
