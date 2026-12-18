import SwiftUI

/// How a template lays itself out in the width it's given, from the theme's ``Theme/Layout``: its width class, its
/// margins and gutter, whether a side column fits beside the main one, where the main column's content sits, whether
/// the template's own bar pins, and how many columns a grid takes.
///
/// The one place the templates turn a width into a layout, so every template switches at the same widths and the same
/// text sizes. At accessibility text sizes, where the theme ``ResolvedTheme/stacksContent``, everything lays out in
/// one column, a grid's included, whatever the width, and a template's own bar scrolls with its content while that
/// shows.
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
    /// Whether a side column, such as a summary or a gallery, fits beside the main column: at a regular width, at a
    /// text size that doesn't stack content, where the main column keeps at least the narrowest column's width. A
    /// template shows one only where it has something to put in it, as ``TemplateColumns`` decides.
    let fitsSideColumn: Bool
    /// The side column's width, where it shows.
    let sideColumnWidth: CGFloat
    /// The widest a column of words and rows may be.
    let readableWidth: CGFloat
    /// Whether the template's own bar, such as its filters, pins above the content: everywhere but at accessibility
    /// text sizes, where a bar of large words would take the screen, so it scrolls with the content, at its top. While
    /// none of the template's content shows, ``TemplateFrame`` pins it at every text size (``pinningTopBar()``).
    private(set) var pinsTopBar: Bool
    /// How many columns a grid takes: one at accessibility text sizes.
    let gridColumns: Int
    /// The width of the main column's content beside a side column: the theme's own measure, the one
    /// ``Theme/verify(overrides:)`` checks.
    private let contentBesideSideColumn: CGFloat

    /// The arrangement in `width` points, where the system gives `sizeClass` as the horizontal size class, for a
    /// theme laying screens out with `layout`, at a text size where it `stacksContent` or not.
    init(width: CGFloat, sizeClass: UserInterfaceSizeClass?, layout: Theme.Layout, stacksContent: Bool) {
        let widthClass = layout.widthClass(forWidth: width, sizeClass: sizeClass)
        let metrics = layout[widthClass]
        self.widthClass = widthClass
        self.width = max(width, 0)
        margin = TokenSafety.length(metrics.margin)
        gutter = TokenSafety.length(metrics.gutter)
        sideColumnWidth = TokenSafety.length(layout.sideColumnWidth)
        readableWidth = max(TokenSafety.length(metrics.readableWidth), 1)
        contentBesideSideColumn = max(layout.mainColumnWidth(besideSideColumnIn: width), 0)
        fitsSideColumn = widthClass == .regular && !stacksContent
            && layout.mainColumnWidth(besideSideColumnIn: width) >= TokenSafety.length(metrics.minimumColumnWidth)
        pinsTopBar = !stacksContent
        gridColumns = stacksContent ? 1 : layout.columns(fitting: width, in: widthClass)
    }

    /// This arrangement with the template's own bar pinned at any text size: how the frame lays the bar out while none
    /// of the template's content shows, loading, empty or failed, as there's nothing then for the bar to cover or to
    /// scroll with, so filters that found nothing stay in reach.
    func pinningTopBar() -> TemplateArrangement {
        var arrangement = self
        arrangement.pinsTopBar = true
        return arrangement
    }

    /// The space at each side of a column of words and rows across `columnWidth` points: the margin, and more on a
    /// wide screen, so the column keeps the readable width, in the middle.
    func readableInset(in columnWidth: CGFloat) -> CGFloat {
        max(margin, (columnWidth - readableWidth) / 2)
    }

    /// Where the main column's content sits, beside a side column at `sideEdge`, or across the whole width where
    /// `sideEdge` is nil.
    ///
    /// Across the whole width, the readable inset at each side. Beside a side column, the margin at the screen's edge
    /// and the gutter at the side column's, each with the same more where the content is wider than the readable
    /// width, so it keeps the readable width in the middle of its room. The content's width there is the theme's own
    /// measure: what's left between the margins after the side column and a gutter.
    func mainColumn(besideSideColumnAt sideEdge: HorizontalEdge?) -> TemplateMainColumn {
        guard let sideEdge else {
            let inset = readableInset(in: width)
            return TemplateMainColumn(isBesideSideColumn: false, leadingInset: inset, trailingInset: inset)
        }
        let extra = max((contentBesideSideColumn - readableWidth) / 2, 0)
        let outer = margin + extra
        let inner = gutter + extra
        return TemplateMainColumn(
            isBesideSideColumn: true,
            leadingInset: sideEdge == .leading ? inner : outer,
            trailingInset: sideEdge == .leading ? outer : inner
        )
    }
}

/// Where a template's main column lays its content out: whether a side column sits beside it, and the space at each
/// side of the content, which keeps a column of words and rows at the readable width.
///
/// Pure value code: it writes nothing to the log.
struct TemplateMainColumn: Equatable {
    /// Whether a side column sits beside the main column, so what the template puts there isn't in the main column
    /// too.
    let isBesideSideColumn: Bool
    /// The space between the main column's leading edge and its content.
    let leadingInset: CGFloat
    /// The space between the content and the main column's trailing edge.
    let trailingInset: CGFloat

    /// The space at each side, for padding the content.
    var insets: EdgeInsets {
        EdgeInsets(top: 0, leading: leadingInset, bottom: 0, trailing: trailingInset)
    }
}
