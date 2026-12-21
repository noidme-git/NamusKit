import SwiftUI

/// A product card's foot: what the card draws beside its button, under its words, inside its surface. The app's
/// accessory starts at the words' leading edge, with the same room for the marks some scripts draw past a line as the
/// words keep, and the cart's control, its plus button or its stepper, sits at the trailing end, on the accessory's
/// line, or under it, from the leading edge, at accessibility sizes. The control's room is as tall as the plus
/// button's taps, whichever control shows, or none, so a card in a grid keeps its height as its plus becomes a stepper
/// or goes, and lines up with a sold-out one.
///
/// - Used by: ``ProductCard``.
struct ProductCardFoot<Accessory: View, Control: View>: View {
    /// The app's control; nil for none.
    let accessory: Accessory?
    /// The space between the accessory and the cart's control.
    let spacing: CGFloat
    /// The least height of the control's room: the plus button's taps at this text size.
    let controlHeight: CGFloat
    /// The cart's control, or nothing where the card offers none.
    @ViewBuilder let control: Control

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let layout = theme.sideBySideLayout(spacing: spacing, stackedSpacing: spacing)
        layout {
            if let accessory {
                accessory
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ZStack {
                // The control's room: as tall as the plus button's taps, whichever control shows, or none.
                Color.clear
                    .frame(width: 0, height: controlHeight)
                control
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.stacksContent ? .leading : .trailing)
        .textMarkRoom()
    }
}

/// Lays out a product card's button and, where the card has one, its ``ProductCardFoot``: the button as tall as its
/// words and the foot together, so its surface runs under the foot, and the foot over the room left under the words,
/// from the words' leading edge, inset by the card's padding. So the foot reads as part of the card while its controls
/// sit beside the card's button, never in it, in one pass with nothing measured afterwards. A card without a foot is
/// its button alone, as it asks.
///
/// The button's label fills the height it's given, from the top, where the card has a foot.
///
/// - Used by: ``ProductCard``.
struct ProductCardFootLayout: Layout {
    /// The room between the foot and the surface's trailing and bottom edges: the card's padding.
    let inset: CGFloat
    /// How far the foot starts from the card's leading edge: where the card's words start.
    let leading: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let card = subviews.first else { return .zero }
        guard subviews.count > 1 else { return card.sizeThatFits(proposal) }
        let cardSize = card.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let width = proposal.width ?? cardSize.width
        let foot = subviews[1].sizeThatFits(footProposal(width: width))
        return CGSize(width: width, height: cardSize.height + foot.height + inset)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let card = subviews.first else { return }
        card.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        guard subviews.count > 1 else { return }
        let footProposal = footProposal(width: bounds.width)
        let foot = subviews[1].sizeThatFits(footProposal)
        subviews[1].place(
            at: CGPoint(x: bounds.minX + leading, y: bounds.maxY - inset - foot.height),
            proposal: ProposedViewSize(width: footProposal.width, height: foot.height)
        )
    }

    /// What the foot is offered in a card `width` wide: the width from the words' leading edge to the inset.
    private func footProposal(width: CGFloat) -> ProposedViewSize {
        ProposedViewSize(width: max(width - leading - inset, 0), height: nil)
    }
}
