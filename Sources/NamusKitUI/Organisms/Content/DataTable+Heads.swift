import SwiftUI

/// A data table's column head, where the column has more than its title: its picture and title, and the button that
/// removes it, where the table removes columns. In the titles' row, the picture over the title, the button at the top
/// beside them; stacked at the accessibility text sizes, the picture, then the title, which wraps, then the button,
/// across the table. VoiceOver skips the picture, which the title names, and reads the title as the table says, since
/// the rows read it; it reaches the button as itself.
struct DataTableColumnHead: View {
    /// Where a head is drawn.
    enum Placement {
        /// Over the column, in the titles' row.
        case titlesRow
        /// Across the table, before its rows, as a stacked table starts.
        case stacked
    }

    /// The column it heads.
    let column: DataTable.Column
    /// Where it's drawn.
    let placement: Placement
    /// What VoiceOver hears of the picture and the title: in the titles' row, what
    /// ``DataTableLook/partsAccessibility(removesColumns:)`` says; nothing stacked, since the rows read the title.
    let partsAccessibility: ViewAccessibility
    /// What its remove button does; nil for a column without one.
    let remove: (() -> Void)?

    @Environment(\.resolvedTheme) private var theme

    /// The head, laid out for its placement.
    var body: some View {
        switch placement {
        case .titlesRow:
            HStack(alignment: .top, spacing: theme.spacing.xSmall) {
                VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                    picture
                    title
                        .fixedSize()
                }
                .viewAccessibility(partsAccessibility)
                removeButton
            }
        case .stacked:
            HStack(alignment: .top, spacing: theme.spacing.small) {
                picture
                title
                    .fixedSize(horizontal: false, vertical: true)
                    .textMarkRoom(.vertical)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .viewAccessibility(partsAccessibility)
                removeButton
            }
            .textMarkLineSpacing()
        }
    }

    /// The column's title, a header's words.
    private var title: some View {
        column.title
            .textRole(DataTableLook.textRole(isHeader: true, isHighlighted: false, tokens: theme.components.dataTable))
    }

    /// The column's picture, a square of the tokens' side, which VoiceOver skips; nothing where it has none.
    @ViewBuilder
    private var picture: some View {
        if let image = column.image {
            let side = theme.components.dataTable.imageSide(in: theme)
            LoadedImage(image, failure: .placeholder)
                .frame(width: side, height: side)
                .viewAccessibility(DataTableLook.pictureAccessibility)
        }
    }

    /// The button that removes the column, named by its title; nothing where it can't be removed.
    @ViewBuilder
    private var removeButton: some View {
        if let remove {
            DataTableLook.removeButton(title: column.title, action: remove)
                .controlSize(.small)
        }
    }
}
