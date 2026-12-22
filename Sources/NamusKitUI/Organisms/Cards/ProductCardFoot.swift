import SwiftUI

/// A product card's foot: what the card draws beside its button, under its words, inside its surface. The app's
/// accessory starts at the words' leading edge, with the same room for the marks some scripts draw past a line as the
/// words keep, and the cart's control, its plus button or its stepper, sits at the trailing end, on the accessory's
/// line where the accessory keeps its whole width beside it, or else under it, from the leading edge, as at
/// accessibility sizes. The control's room is as tall as the plus button's taps, whichever control shows, or none, so a
/// card in a grid keeps its height as its plus becomes a stepper or goes, and lines up with a sold-out one, where the
/// accessory fits beside either.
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
        ProductCardFootRow(spacing: spacing, stacks: theme.stacksContent) {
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
        .textMarkRoom()
    }
}

/// The app's accessory and the cart's control in a product card's foot, `spacing` apart: on one line, the control at
/// the trailing end, where the accessory's own width fits beside the control's; else, and always where the theme
/// `stacks` content, the accessory over the control, both from the leading edge. So the accessory's words never break
/// to make room for a wider control. A control alone sits at the trailing end, or the leading edge where it `stacks`.
/// Laid out in one pass, and mirrored in right-to-left languages, as every layout is.
struct ProductCardFootRow: Layout {
    let spacing: CGFloat
    let stacks: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let control = subviews.last else { return .zero }
        let controlSize = control.sizeThatFits(.unspecified)
        guard subviews.count > 1, let accessory = subviews.first else {
            return CGSize(width: proposal.width ?? controlSize.width, height: controlSize.height)
        }
        if isBeside(accessory, controlWidth: controlSize.width, in: proposal.width) {
            let accessorySize = accessory.sizeThatFits(accessoryProposal(controlWidth: controlSize.width, in: proposal))
            return CGSize(
                width: proposal.width ?? accessorySize.width + spacing + controlSize.width,
                height: max(accessorySize.height, controlSize.height)
            )
        }
        let accessorySize = accessory.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(
            width: proposal.width ?? max(accessorySize.width, controlSize.width),
            height: accessorySize.height + spacing + controlSize.height
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let control = subviews.last else { return }
        let controlSize = control.sizeThatFits(.unspecified)
        guard subviews.count > 1, let accessory = subviews.first else {
            let edge = stacks ? bounds.minX : bounds.maxX - controlSize.width
            control.place(at: CGPoint(x: edge, y: bounds.minY), proposal: ProposedViewSize(controlSize))
            return
        }
        if isBeside(accessory, controlWidth: controlSize.width, in: bounds.width) {
            let accessoryProposal = accessoryProposal(
                controlWidth: controlSize.width,
                in: ProposedViewSize(bounds.size)
            )
            accessory.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: accessoryProposal)
            control.place(
                at: CGPoint(x: bounds.maxX, y: bounds.midY),
                anchor: .trailing,
                proposal: ProposedViewSize(controlSize)
            )
            return
        }
        let accessoryProposal = ProposedViewSize(width: bounds.width, height: nil)
        let accessorySize = accessory.sizeThatFits(accessoryProposal)
        accessory.place(at: bounds.origin, proposal: accessoryProposal)
        control.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + accessorySize.height + spacing),
            proposal: ProposedViewSize(controlSize)
        )
    }

    /// Whether `accessory` sits beside a control `controlWidth` wide in a foot `width` wide: never where the foot
    /// stacks; else where the accessory's own width, the whole of its words on one line, fits beside the control.
    private func isBeside(_ accessory: LayoutSubview, controlWidth: CGFloat, in width: CGFloat?) -> Bool {
        guard !stacks else { return false }
        guard let width else { return true }
        return accessory.sizeThatFits(.unspecified).width + spacing + controlWidth <= width
    }

    /// What the accessory is offered beside a control `controlWidth` wide: the width the control leaves.
    private func accessoryProposal(controlWidth: CGFloat, in proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width.map { max($0 - controlWidth - spacing, 0) }, height: nil)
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
