import SwiftUI

extension View {
    /// Draws the sheet this view is the content of on the theme's ``SurfaceRole/sheet`` surface, reaching the sheet's
    /// edges, in place of the system's own background: the one way a kit view presented in a sheet, or presenting one,
    /// gives it the theme's look, as every other surface takes its role's.
    ///
    /// Apply it to the sheet's content as a whole, around any navigation stack the sheet brings, so it holds for every
    /// screen the stack shows.
    ///
    /// - Used by: ``Footnote``'s explanation, ``FilterSheet``, the kit's report sheet
    ///   (`reportSheet(item:title:question:reasons:report:)`), the kit's offer sheet
    ///   (`offerEntry(isPresented:step:currencyCode:suggested:onSend:)`), ``SheetTemplate`` and
    ///   ``VoiceSearchOverlay``.
    func sheetSurface() -> some View {
        presentationBackground {
            SheetSurfaceBackground()
        }
    }
}

/// What a kit sheet is drawn on: the theme's surface for ``SurfaceRole/sheet``, reaching every edge of the sheet,
/// under its safe areas too.
struct SheetSurfaceBackground: View {
    var body: some View {
        Color.clear.surface(.sheet, extendingInto: .all)
    }
}
