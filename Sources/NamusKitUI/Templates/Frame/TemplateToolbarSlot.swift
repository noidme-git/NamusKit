import SwiftUI

/// A template's slot in the toolbar: an item at `placement` where the slot holds something, and none where it's empty,
/// as a slot the app left out or filled with an `if` that's false, so an empty slot leaves no empty item in the bar.
///
/// The slot is told empty by what it holds, as ``TemplateSlot`` tells it, but with no branch around the screen: the
/// screen keeps its identity, and its state, as the slot fills and empties, and only the item comes and goes. The item
/// draws the slot itself, so what the toolbar sets reaches it.
struct TemplateToolbarSlot<Slot: View>: ViewModifier {
    /// Where the item sits in the toolbar.
    let placement: ToolbarItemPlacement
    /// The app's slot.
    let slot: Slot

    func body(content: Content) -> some View {
        Group(subviews: slot) { parts in
            content
                .toolbar {
                    if !parts.isEmpty {
                        ToolbarItem(placement: placement) {
                            slot
                        }
                    }
                }
        }
    }
}
