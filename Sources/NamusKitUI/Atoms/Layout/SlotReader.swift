import SwiftUI

/// What an app put in a component's slot, read by what it holds rather than by its type: `content` is given the slot's
/// parts, none where the slot holds nothing, as a slot the app left out (an `EmptyView`) or filled with an `if` that's
/// false. A slot's type can't say that: an `if` that's false is an optional view, not an `EmptyView`, so a component
/// that asked its type laid out, drew or wrote to its log a part that wasn't there.
///
/// The one owner, at every level, of how the kit tells a slot that holds nothing. `content` draws either way, with no
/// branch around it, so what's around the slot keeps its identity and its state as the slot fills and empties; a
/// component that draws one thing or another for an empty slot branches on `parts.isEmpty` inside it, as the
/// templates' slots do. A component draws the parts, or the slot itself where what it sets around the slot, such as a
/// style or a toolbar's, must reach what the app put there.
///
/// ```swift
/// SlotReader(summary) { parts in
///     BarLayout {
///         if !parts.isEmpty { summary }
///         button.frame(maxWidth: parts.isEmpty ? .infinity : nil)
///     }
/// }
/// ```
struct SlotReader<Slot: View, Content: View>: View {
    private let slot: Slot
    private let content: (SubviewsCollection) -> Content

    /// `content`, given what `slot` holds.
    init(_ slot: Slot, @ViewBuilder content: @escaping (_ parts: SubviewsCollection) -> Content) {
        self.slot = slot
        self.content = content
    }

    var body: some View {
        Group(subviews: slot) { parts in
            content(parts)
        }
    }
}
