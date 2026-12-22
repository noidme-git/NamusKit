import SwiftUI

/// How a data table frames a part of its grid, a cell's words or a column's head: padded, with room for marks above
/// and below, measured into the table's heights by where it sits, as tall as its row's tallest cell on either side, so
/// the first column lines up with the others, on the highlight where its row or column has one, over the separator
/// under its row. The titles' row sits on its cells' bottom edge, the rows on their middle.
struct DataTableCellFrame: ViewModifier {
    /// Where the part sits, by its row's and its column's identities, which its height is kept by.
    let position: DataTableLook.Cell
    /// How tall its row's tallest cell was measured; nil before it is.
    let rowHeight: CGFloat?
    /// Whether its row or its column is highlighted.
    let isHighlighted: Bool
    /// The heights the table keeps its cells at.
    @Binding var heights: DataTableLook.CellHeights

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let tokens = theme.components.dataTable
        content
            .padding(tokens.cellPadding(in: theme))
            .textMarkRoom(.vertical)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                if heights[position] != height {
                    heights.measured(height, at: position)
                }
            }
            .frame(minHeight: rowHeight, alignment: position.row == nil ? .bottomLeading : .leading)
            .tableHighlight(isHighlighted, tone: tokens.resolvedHighlightTone)
            .overlay(alignment: .bottom) {
                Separator()
            }
    }
}

/// How a data table stacked at the accessibility text sizes frames a part, a row or a column's head: padded, the width
/// of the table, on the highlight where it has one, over the separator under it.
struct DataTableStackedFrame: ViewModifier {
    /// Whether the row, or the column a head heads, is highlighted.
    let isHighlighted: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let tokens = theme.components.dataTable
        content
            .padding(tokens.cellPadding(in: theme))
            .frame(maxWidth: .infinity, alignment: .leading)
            .tableHighlight(isHighlighted, tone: tokens.resolvedHighlightTone)
            .overlay(alignment: .bottom) {
                Separator()
            }
    }
}

extension View {
    /// This part of a table on its highlight where `isHighlighted`: the theme's selected surface in `tone`, as
    /// ``DataTableLook/highlight(tone:)`` asks for it, filling the part.
    fileprivate func tableHighlight(_ isHighlighted: Bool, tone: Tone) -> some View {
        background {
            if isHighlighted {
                Color.clear.surface(DataTableLook.highlight(tone: tone), in: Rectangle())
            }
        }
    }
}
