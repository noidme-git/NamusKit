import SwiftUI

/// An icon's sizes.
enum IconMetrics {
    /// How far apart a doubled glyph's two copies sit, as a share of one copy's width: they overlap by the rest.
    static let doubledOffset: CGFloat = 0.42
    /// Every text size: an icon grows with its text.
    static let anyTextSize: ClosedRange<DynamicTypeSize> = .xSmall ... .accessibility5
}

/// An icon's glyph, in its colour. A symbol drawn once is one image; one drawn twice adds its second copy beside the
/// first, in a layout that keeps the first copy's identity, so a change of status between the two moves no more than
/// the second copy. ``IconTile`` puts the same face on its filled shape.
struct IconFace: View {
    let glyph: Icon.Glyph
    /// The glyph's colour; nil to keep the colour of what it sits on.
    let color: Color?
    let fitsFrame: Bool

    var body: some View {
        let layout = glyph.isDoubled
            ? AnyLayout(OverlappedPair(offset: IconMetrics.doubledOffset))
            : AnyLayout(ZStackLayout())
        layout {
            image
            if glyph.isDoubled {
                image
            }
        }
        .foregroundStyle(orInherited: color)
    }

    /// The glyph's image: sized by the font, or, for an icon that fits its frame, resized to fit it, keeping its
    /// proportions. Whether it fits never changes for an icon, so it keeps its identity.
    @ViewBuilder private var image: some View {
        if fitsFrame {
            Image(systemName: glyph.systemImage)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: glyph.systemImage)
        }
    }
}

/// Two copies of a view, the second placed `offset` of a copy's width after the first, so they overlap by the rest.
/// Its vertical guides, text baselines included, are the first copy's, so a doubled icon lines up with the text
/// beside it as a single one does.
private struct OverlappedPair: Layout {
    let offset: CGFloat

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard let first = subviews.first else { return nil }
        return bounds.minY + first.dimensions(in: ProposedViewSize(first.sizeThatFits(.unspecified)))[guide]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let size = first.sizeThatFits(.unspecified)
        return CGSize(width: size.width * (1 + offset), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let size = first.sizeThatFits(.unspecified)
        for (index, subview) in subviews.enumerated() {
            let origin = CGPoint(x: bounds.minX + CGFloat(index) * size.width * offset, y: bounds.minY)
            subview.place(at: origin, proposal: ProposedViewSize(size))
        }
    }
}
