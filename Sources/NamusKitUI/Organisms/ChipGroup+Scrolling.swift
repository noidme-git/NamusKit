import SwiftUI

/// A chip group's chips on one line that scrolls sideways from the leading edge, keeping a chosen chip in view: the
/// first chosen as the line shows, and each one a person or the app chooses, so a choice past the edge never hides.
struct ChipGroupScrollingLine<Chips: View>: View {
    /// The identifiers of the chosen options.
    let chosen: Set<String>
    /// The group's options, in order, each chip keyed by its identifier.
    let options: [FilterFacet.Option]
    /// The space between the chips.
    let spacing: CGFloat
    /// The chips, then whatever follows them.
    @ViewBuilder let chips: Chips

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: spacing) {
                    chips
                }
            }
            .scrollIndicators(.hidden)
            .onAppear {
                bringIntoView(ChipGroupLook.chipToShow(chosen: chosen, in: options), with: reader)
            }
            .onChange(of: chosen) { previously, now in
                bringIntoView(ChipGroupLook.chipToShow(chosen: now, previously: previously, in: options), with: reader)
            }
        }
    }

    /// Scrolls the line the least way that shows the chip `id` whole, at once, with no motion of its own. Nothing for
    /// nil.
    private func bringIntoView(_ id: String?, with reader: ScrollViewProxy) {
        guard let id else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reader.scrollTo(id)
        }
    }
}
