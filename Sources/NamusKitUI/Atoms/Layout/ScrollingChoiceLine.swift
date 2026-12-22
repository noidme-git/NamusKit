import SwiftUI

/// Choices on one line that scrolls sideways from the leading edge, keeping a chosen one in view: the first chosen as
/// the line shows, and each one a person or the app chooses after, so a choice past the edge never hides.
///
/// It brings a choice into view the least way that shows it whole, at once, with no motion of its own. It finds each
/// choice by its identity, so the content keys each choice by its identifier, as a `ForEach` over the choices does.
///
/// - Used by: ``ChipGroup``'s scrolling layout, and ``SwatchPicker``'s tiles.
struct ScrollingChoiceLine<Content: View>: View {
    /// The identifiers of the chosen choices.
    let chosen: Set<String>
    /// The identifiers of the choices on the line, in its order.
    let order: [String]
    /// The space between the choices.
    let spacing: CGFloat
    /// How the choices line up across the line.
    var alignment = VerticalAlignment.center
    /// The choices, then whatever follows them.
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(alignment: alignment, spacing: spacing) {
                    content
                }
            }
            .scrollIndicators(.hidden)
            .onAppear {
                bringIntoView(ScrollingChoiceLineLook.choiceToShow(chosen: chosen, in: order), with: reader)
            }
            .onChange(of: chosen) { previously, now in
                let shown = ScrollingChoiceLineLook.choiceToShow(chosen: now, previously: previously, in: order)
                bringIntoView(shown, with: reader)
            }
        }
    }

    /// Scrolls the line the least way that shows the choice `id` whole, at once, with no motion of its own. Nothing
    /// for nil.
    private func bringIntoView(_ id: String?, with reader: ScrollViewProxy) {
        guard let id else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reader.scrollTo(id)
        }
    }
}

/// Which choice a scrolling line keeps in view.
enum ScrollingChoiceLineLook {
    /// The choice the line brings into view, from what's `chosen` now and what was chosen `previously`: the first, in
    /// the line's `order`, chosen now and not before. So as the line shows, with nothing before, its first chosen
    /// choice; as a person or the app chooses another, that one; and as one is cleared, none, so the line stays where
    /// the person left it. Nil for none.
    static func choiceToShow(chosen: Set<String>, previously: Set<String> = [], in order: [String]) -> String? {
        order.first { chosen.contains($0) && !previously.contains($0) }
    }
}
