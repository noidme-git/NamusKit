import SwiftUI

/// Lays its views out side by side in columns of one width, top-aligned, at every size it's offered: with a width,
/// each column takes an equal share of it; without one, each is as wide as the widest view's ideal width.
///
/// An `HStack` of views that each fill their width means the same, but measures them apart from how it places them:
/// asked for its ideal size, it adds the views' ideal widths, then shares that width out equally, so a view with long
/// words wraps onto more lines than the height it asked for, and draws outside it. This asks for the size it then
/// draws at.
///
/// ```swift
/// EqualColumnsLayout {
///     ForEach(steps) { step in StepColumn(step) }
/// }
/// ```
///
/// It keeps the views' order, which a right-to-left layout mirrors, and writes nothing to the log.
///
/// - Made of: a SwiftUI `Layout`.
/// - Used by: ``StepProgress``.
struct EqualColumnsLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let column = Self.columnWidth(
            count: subviews.count,
            width: proposal.width,
            idealWidths: { subviews.map { $0.sizeThatFits(.unspecified).width } }
        )
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        return CGSize(width: column * CGFloat(subviews.count), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let column = bounds.width / CGFloat(subviews.count)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + column * CGFloat(index), y: bounds.minY),
                proposal: ProposedViewSize(width: column, height: nil)
            )
        }
    }

    /// The width of each of `count` columns: an equal share of `width` where it's given and finite, and otherwise the
    /// widest of the views' `idealWidths`, which are only measured then.
    static func columnWidth(count: Int, width: CGFloat?, idealWidths: () -> [CGFloat]) -> CGFloat {
        guard count > 0 else { return 0 }
        if let width, width.isFinite {
            return max(width, 0) / CGFloat(count)
        }
        return idealWidths().max() ?? 0
    }
}
