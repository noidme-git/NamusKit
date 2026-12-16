import SwiftUI

/// How a template lays itself out in the width it's given, from the theme's ``Theme/Layout``: its width class, its
/// margins and gutter, whether a side column fits beside the main one, how wide each is, and how many columns a grid
/// takes.
///
/// The one place the templates turn a width into a layout, so every template switches at the same widths and the same
/// text sizes. At accessibility text sizes, where the theme ``ResolvedTheme/stacksContent``, everything lays out in
/// one column, a grid's included, whatever the width.
///
/// Pure value code: it writes nothing to the log.
struct TemplateArrangement: Equatable {
    /// The width class the template is drawn at.
    let widthClass: Theme.WidthClass
    /// The width the template is given, in points, its margins included.
    let width: CGFloat
    /// The space between the screen's edges and the content.
    let margin: CGFloat
    /// The space between two columns, and between the rows of a grid.
    let gutter: CGFloat
    /// Whether a side column, such as a summary or a gallery, sits beside the main column, rather than in it.
    let showsSideColumn: Bool
    /// The side column's width, where it shows.
    let sideColumnWidth: CGFloat
    /// The widest a column of words and rows may be.
    let readableWidth: CGFloat
    /// How many columns a grid takes: one at accessibility text sizes.
    let gridColumns: Int

    /// The arrangement in `width` points, where the system gives `sizeClass` as the horizontal size class, for a
    /// theme laying screens out with `layout`, at a text size where it `stacksContent` or not, for a template that
    /// has a side column to show, or not.
    init(
        width: CGFloat,
        sizeClass: UserInterfaceSizeClass?,
        layout: Theme.Layout,
        stacksContent: Bool,
        hasSideColumn: Bool
    ) {
        let widthClass = layout.widthClass(forWidth: width, sizeClass: sizeClass)
        let metrics = layout[widthClass]
        self.widthClass = widthClass
        self.width = max(width, 0)
        margin = TokenSafety.length(metrics.margin)
        gutter = TokenSafety.length(metrics.gutter)
        sideColumnWidth = TokenSafety.length(layout.sideColumnWidth)
        readableWidth = max(TokenSafety.length(metrics.readableWidth), 1)
        showsSideColumn = hasSideColumn && widthClass == .regular && !stacksContent
            && layout.mainColumnWidth(besideSideColumnIn: width) >= TokenSafety.length(metrics.minimumColumnWidth)
        gridColumns = stacksContent ? 1 : layout.columns(fitting: width, in: widthClass)
    }

    /// How wide the main column is, its margins included: the whole width, or what the side column and the margin
    /// beyond it leave. The main column's own inset at that side, at least a margin, is the space between the two.
    var mainColumnWidth: CGFloat {
        guard showsSideColumn else { return width }
        return max(width - sideColumnWidth - margin, 0)
    }

    /// The space at each side of a column of words and rows in `columnWidth` points: the margin, and more on a wide
    /// screen, so the column keeps the readable width, in the middle.
    func readableInset(in columnWidth: CGFloat) -> CGFloat {
        max(margin, (columnWidth - readableWidth) / 2)
    }
}
