import SwiftUI

/// Lays its views out one under another, `spacing` apart, in a column as wide as its widest view would like to be, up
/// to the width it's offered, and offers every view that width: a view that fills its width, such as a time aligned
/// to the trailing edge, spans the column without widening it, and long words wrap at the width offered.
///
/// A `VStack` fixed at its ideal width with `fixedSize(horizontal:vertical:)`, around views that fill their width,
/// means the same until the words are longer than the width offered: fixed at its ideal width, the stack keeps them on
/// one line and draws past the screen. This takes the narrower of the two widths.
///
/// ```swift
/// SnugColumnLayout(spacing: theme.spacing.xxSmall) {
///     Text(message)
///     TimestampLine(date).frame(maxWidth: .infinity, alignment: .trailing)
/// }
/// ```
///
/// Each view sits at the column's leading edge, which a right-to-left layout mirrors. It writes nothing to the log.
///
/// - Made of: a SwiftUI `Layout`.
/// - Used by: ``Bubble``.
struct SnugColumnLayout: Layout {
    /// Where views stack in a column: the top of each, in order, and the column's height.
    struct Stacked: Equatable {
        /// The top of each view, from the column's top.
        var tops: [CGFloat]
        /// The height of the whole column.
        var height: CGFloat
    }

    /// The space between one view and the next.
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = Self.columnWidth(
            offered: proposal.width,
            idealWidths: subviews.map { $0.sizeThatFits(.unspecified).width }
        )
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: Self.stacked(heights, spacing: spacing).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height }
        let tops = Self.stacked(heights, spacing: spacing).tops
        for index in subviews.indices {
            subviews[index].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + tops[index]),
                proposal: ProposedViewSize(width: bounds.width, height: heights[index])
            )
        }
    }

    /// The column's width: the widest of the views' `idealWidths`, or the width `offered` where that's narrower.
    static func columnWidth(offered: CGFloat?, idealWidths: [CGFloat]) -> CGFloat {
        let widest = idealWidths.max() ?? 0
        guard let offered, offered.isFinite else { return widest }
        return min(widest, max(offered, 0))
    }

    /// Views of `heights` stacked from the top, `spacing` between each and the next.
    static func stacked(_ heights: [CGFloat], spacing: CGFloat) -> Stacked {
        var tops: [CGFloat] = []
        var next: CGFloat = 0
        for height in heights {
            tops.append(next)
            next += height + spacing
        }
        return Stacked(tops: tops, height: heights.isEmpty ? 0 : next - spacing)
    }
}
