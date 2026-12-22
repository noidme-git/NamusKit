import SwiftUI

/// Values that change how data tables look: the tone of a highlighted row or column, the role of the words in the
/// cells, the padding inside each cell, and the side of a column's picture. ``DataTable`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. Lengths are in points at the regular density, before the
/// theme's density scales them.
///
/// ```swift
/// SizeGuide()
///     .componentTokens(\.dataTable, DataTableTokens(highlightTone: .success))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``): the highlight
/// is the theme's selected surface in that tone, edged in it where the theme outlines selection. A highlighted row's or
/// column's words are heavier too, and VoiceOver says a row is selected and a column's cells highlighted, so neither
/// shows by colour alone.
public struct DataTableTokens: Sendable, Hashable {
    /// The tone a highlighted row or column is drawn in. Nil: the accent.
    public var highlightTone: Tone?
    /// The role of the words in the cells. Nil: ``TextRole/body``.
    public var cellTextRole: TextRole?
    /// The padding inside each cell, in points. Nil: the theme's small space.
    public var cellPadding: CGFloat?
    /// The side of a column's square picture, over its title, in points. Nil: the theme's large ring diameter.
    public var imageSide: CGFloat?

    /// Creates data table tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - highlightTone: The tone a highlighted row or column is drawn in.
    ///   - cellTextRole: The role of the words in the cells.
    ///   - cellPadding: The padding inside each cell, in points.
    ///   - imageSide: The side of a column's square picture, in points.
    public init(
        highlightTone: Tone? = nil,
        cellTextRole: TextRole? = nil,
        cellPadding: CGFloat? = nil,
        imageSide: CGFloat? = nil
    ) {
        self.highlightTone = highlightTone
        self.cellTextRole = cellTextRole
        self.cellPadding = cellPadding
        self.imageSide = imageSide
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: DataTableTokens) -> DataTableTokens {
        DataTableTokens(
            highlightTone: overrides.highlightTone ?? highlightTone,
            cellTextRole: overrides.cellTextRole ?? cellTextRole,
            cellPadding: overrides.cellPadding ?? cellPadding,
            imageSide: overrides.imageSide ?? imageSide
        )
    }

    /// The tone a highlighted row or column is drawn in.
    var resolvedHighlightTone: Tone {
        highlightTone ?? .accent
    }

    /// The role of the words in the cells.
    var resolvedCellTextRole: TextRole {
        cellTextRole ?? .body
    }

    /// The padding inside each cell in `theme`.
    func cellPadding(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(cellPadding, otherwise: theme.spacing.small, in: theme)
    }

    /// The side of a column's square picture in `theme`: a large ring's diameter, as the theme gives it, unless the
    /// tokens set one.
    func imageSide(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(imageSide, in: theme, standard: theme.sizes.ringDiameter(.large))
    }
}
