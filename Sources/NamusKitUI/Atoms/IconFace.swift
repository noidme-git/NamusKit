import SwiftUI

/// An icon's sizes and shapes.
enum IconMetrics {
    /// A filled icon's side, as a multiple of its text style's size: the glyph with a margin around it.
    static let filledSideToTextSize: CGFloat = 1.7
    /// How far a filled icon's shape grows with the text: up to twice its size, as icon buttons do; its glyph stops
    /// with it at ``filledTextSizes``.
    static let filledGrowth = DynamicTypeGrowth.twice
    /// How far apart a doubled glyph's two copies sit, as a share of one copy's width: they overlap by the rest.
    static let doubledOffset: CGFloat = 0.42
    /// The text style a filled icon without one is sized to, glyph and shape alike.
    static let filledTextStyle = Font.TextStyle.body
    /// The text sizes a filled icon follows: up to the second accessibility size, about twice its default size, so
    /// a row of them stays beside its text.
    static let filledTextSizes: ClosedRange<DynamicTypeSize> = .xSmall ... .accessibility2
    /// Every text size: an icon that isn't filled grows with its text.
    static let anyTextSize: ClosedRange<DynamicTypeSize> = .xSmall ... .accessibility5

    /// The side of a filled icon sized to `textStyle` while text is drawn at `textScale` times its default size, in
    /// whole points: grown with larger text, up to twice, and kept for smaller text.
    static func filledSide(textStyle: Font.TextStyle, textScale: CGFloat) -> CGFloat {
        filledGrowth.scaled(Typography.pointSize(of: textStyle) * filledSideToTextSize, textScale: textScale)
    }

    /// The shape a filled icon's glyph sits on: a circle, or a square with the theme's small corners.
    static func shape(_ shape: Icon.FillShape, corners: Theme.Corners) -> SurfaceShape {
        switch shape {
        case .circle: .circle
        case .roundedSquare: .roundedRectangle(radius: corners.small)
        }
    }
}

/// An icon's glyph, in its colour, on its filled shape when it has one. A symbol drawn once is one image; one drawn
/// twice adds its second copy beside the first, in a layout that keeps the first copy's identity, so a change of
/// status between the two moves no more than the second copy.
struct IconFace: View {
    let glyph: Icon.Glyph
    let style: IconStyle<Color>
    let shape: SurfaceShape?
    let fitsFrame: Bool

    @ScaledMetric private var textScale: CGFloat
    private let textStyle: Font.TextStyle

    init(
        glyph: Icon.Glyph,
        style: IconStyle<Color>,
        textStyle: Font.TextStyle?,
        shape: SurfaceShape?,
        fitsFrame: Bool
    ) {
        self.glyph = glyph
        self.style = style
        self.shape = shape
        self.fitsFrame = fitsFrame
        self.textStyle = textStyle ?? IconMetrics.filledTextStyle
        _textScale = ScaledMetric(wrappedValue: 100, relativeTo: textStyle ?? IconMetrics.filledTextStyle)
    }

    var body: some View {
        let side = shape.map { _ in IconMetrics.filledSide(textStyle: textStyle, textScale: textScale / 100) }
        let layout = glyph.isDoubled
            ? AnyLayout(OverlappedPair(offset: IconMetrics.doubledOffset))
            : AnyLayout(ZStackLayout())
        layout {
            image
            if glyph.isDoubled {
                image
            }
        }
        .foregroundStyle(orInherited: style.glyph)
        .frame(width: side, height: side)
        .background {
            if let shape, let fill = style.fill {
                shape.fill(fill)
            }
        }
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
