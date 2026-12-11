import NamusKitCore
import SwiftUI

/// A table that works on a phone: a size chart in centimetres or inches, a comparison, a table of matches or of
/// specifications. Its first column stays put while the rest scroll sideways, so each row keeps its name in view.
///
/// ```swift
/// @State private var unit = 0
///
/// DataTable(
///     columns: [Text("Size"), Text("Chest"), Text("Waist")],
///     rows: chart.rows(in: unit == 0 ? .centimeters : .inches).map { row in
///         DataTable.Row(id: row.size, header: Text(row.size), cells: row.values.map { Text($0) })
///     },
///     highlightedRow: chart.index(of: recommendedSize),
///     units: [Text("cm"), Text("in")],
///     unit: $unit
/// )
/// ```
///
/// SwiftUI's `Table` shows only its first column at a phone's width, so this draws its own: the first column, the
/// rows' names under the first column's title, beside the other columns, which scroll sideways together under their
/// titles. Every column is as wide as its widest cell, and each row as tall as its tallest cell on either side, so the
/// two sides line up whatever the text size. A row or a column the app highlights, such as the person's size, is drawn
/// on the tokens' tone's quiet surface with heavier words, and VoiceOver says a highlighted row is selected, so it
/// never shows by colour alone. A cell the app leaves empty shows a dash. With more than one unit, a segmented picker
/// over the table switches them; the app gives the rows in the chosen unit, since the kit never converts a value.
///
/// - States: a highlighted row or column; scrolled sideways; each unit; empty cells.
/// - Interactions: scroll sideways; tap a row, when the app gives `onRowTap`; switch units.
///
/// VoiceOver reads the table as a "Table" group with how many rows it has, then row by row, each with its headers:
/// "Size: M", then "Chest: 96 cm, Waist: 81 cm", and "Selected" for a highlighted row; the titles and the cells as
/// drawn are left out, so nothing is read twice, and an empty cell isn't read. A row people can tap is a button, with
/// the theme's focus ring, taking taps over at least ``HitArea/minimumSize``; Voice Control answers to its name. It
/// writes to the log under "ui.data-table": at debug, how many rows and columns it shows as it appears and as that
/// changes; at info, each row tapped and each unit chosen, by index. Never a title or a cell.
///
/// Don't use it for a list of things people open: those are rows. Don't put more than a few words in a cell: a cell
/// doesn't wrap, so a long one makes a wide column.
///
/// - Made of: the cells' words in text roles, a ``Separator`` under each row, the highlight on the tone's quiet surface
///   and a segmented `Picker` for the units, from ``DataTableTokens``.
/// - Used by: an app's size guides, comparisons, plan details and specifications.
public struct DataTable: View {
    /// One row of a table: its name, in the first column, and its cells, one for each of the other columns.
    public struct Row: Sendable, Identifiable {
        /// The row's identity among the table's rows.
        public var id: String
        /// The row's name, shown in the first column, such as a size.
        public var header: Text
        /// The row's cells, in the order of the columns after the first; nil for an empty cell, and missing cells at
        /// the end are empty too.
        public var cells: [Text?]

        /// Creates a row.
        ///
        /// - Parameters:
        ///   - id: The row's identity among the table's rows.
        ///   - header: The row's name, shown in the first column.
        ///   - cells: The row's cells, in the order of the columns after the first; nil for an empty cell.
        public init(id: String, header: Text, cells: [Text?]) {
            self.id = id
            self.header = header
            self.cells = cells
        }
    }

    private let columns: [Text]
    private let rows: [Row]
    private let highlightedRow: Int?
    private let highlightedColumn: Int?
    private let units: [Text]
    private let unit: Binding<Int>
    private let onRowTap: ((Int) -> Void)?

    /// Creates a table.
    ///
    /// - Parameters:
    ///   - columns: The columns' titles, the first column's first, such as "Size", "Chest" and "Waist".
    ///   - rows: The rows, in order.
    ///   - highlightedRow: The index of a row to highlight, such as the person's size; none by default.
    ///   - highlightedColumn: The index of a column to highlight, counted from the first; none by default.
    ///   - units: The names of the units the app can show the rows in, such as "cm" and "in"; with fewer than two,
    ///     the default, no picker shows.
    ///   - unit: The index of the unit the rows are in; the first by default.
    ///   - onRowTap: What a tap on a row does, given its index; nil, the default, for rows people only read.
    public init(
        columns: [Text],
        rows: [Row],
        highlightedRow: Int? = nil,
        highlightedColumn: Int? = nil,
        units: [Text] = [],
        unit: Binding<Int> = .constant(0),
        onRowTap: ((Int) -> Void)? = nil
    ) {
        self.columns = columns
        self.rows = rows
        self.highlightedRow = highlightedRow
        self.highlightedColumn = highlightedColumn
        self.units = units
        self.unit = unit
        self.onRowTap = onRowTap
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var cellHeights: [DataTableLook.Cell: CGFloat] = [:]

    /// The units' picker over the table.
    public var body: some View {
        let shape = DataTableLook.Shape(columns: columns.count, rows: rows.count)
        let events = DataTableEvents(log: log)
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            if units.count > 1 {
                Picker(selection: DataTableLook.unitBinding(unit, events: events)) {
                    ForEach(units.indices, id: \.self) { index in
                        units[index].tag(index)
                    }
                } label: {
                    Text(DataTableLook.unitsName)
                }
                .pickerStyle(.segmented)
            }
            HStack(alignment: .top, spacing: 0) {
                firstColumn(events: events)
                ScrollView(.horizontal) {
                    otherColumns(events: events)
                }
                .viewAccessibility(.hidden)
            }
            .viewAccessibility(DataTableLook.accessibility(rows: rows.count))
        }
        .logsShowing(shape, as: DataTableEvents.self)
        .onChange(of: rows.map(\.id)) {
            cellHeights = [:]
        }
    }

    /// The first column: its title over the rows' names, which VoiceOver reads row by row with every header.
    private func firstColumn(events: DataTableEvents) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                cell(columns.first, at: DataTableLook.Cell(row: nil, column: 0), isHeader: true)
                    .viewAccessibility(.hidden)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                GridRow {
                    rowName(row, at: index, events: events)
                }
            }
        }
        .fixedSize()
    }

    /// A row's name: a button where rows can be tapped, read with the row's headers and cells.
    @ViewBuilder
    private func rowName(_ row: Row, at index: Int, events: DataTableEvents) -> some View {
        let content = cell(row.header, at: DataTableLook.Cell(row: index, column: 0), isHeader: true)
        let accessibility = DataTableLook.rowAccessibility(
            row,
            columns: columns,
            isHighlighted: index == highlightedRow,
            isTappable: onRowTap != nil
        )
        if let onRowTap {
            Button {
                DataTableLook.tapRow(index, events: events, onRowTap: onRowTap)
            } label: {
                content
            }
            .buttonStyle(MarkButtonStyle(focusShape: .rectangle))
            .viewAccessibility(accessibility)
        } else {
            content
                .viewAccessibility(accessibility)
        }
    }

    /// The columns after the first, under their titles, which scroll sideways together.
    private func otherColumns(events: DataTableEvents) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(columns.dropFirst().enumerated()), id: \.offset) { offset, title in
                    cell(title, at: DataTableLook.Cell(row: nil, column: offset + 1), isHeader: true)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                GridRow {
                    ForEach(1..<max(columns.count, 1), id: \.self) { column in
                        cell(
                            DataTableLook.cell(of: row, column: column),
                            at: DataTableLook.Cell(row: index, column: column),
                            isHeader: false
                        )
                    }
                }
                .contentShape(.rect)
                .onTapGesture {
                    guard let onRowTap else { return }
                    DataTableLook.tapRow(index, events: events, onRowTap: onRowTap)
                }
            }
        }
        .fixedSize()
    }

    /// One cell: its words, or a dash where it's empty, padded, as tall as its row's tallest cell on either side, on
    /// the highlight where its row or column has one, over the separator under its row.
    private func cell(_ words: Text?, at position: DataTableLook.Cell, isHeader: Bool) -> some View {
        let tokens = theme.components.dataTable
        let isHighlighted = position.row.map { $0 == highlightedRow } == true || position.column == highlightedColumn
        let role = DataTableLook.textRole(isHeader: isHeader, isHighlighted: isHighlighted, tokens: tokens)
        return (words ?? Text(verbatim: DataTableLook.emptyCell))
            .textRole(role)
            .fixedSize()
            .padding(tokens.cellPadding(in: theme))
            .textMarkRoom(.vertical)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                cellHeights[position] = height
            }
            .frame(
                minHeight: DataTableLook.rowHeight(position.row, in: cellHeights),
                alignment: isHeader && position.row == nil ? .bottomLeading : .leading
            )
            .background {
                if isHighlighted {
                    Rectangle().fill(theme.palette[tokens.resolvedHighlightTone].surface)
                }
            }
            .overlay(alignment: .bottom) {
                Separator()
            }
    }
}

#Preview("Data table") {
    @Previewable @State var unit = 0
    ThemesPreview {
        DataTable(
            columns: [Text(verbatim: "Size"), Text(verbatim: "Chest"), Text(verbatim: "Waist"), Text(verbatim: "Hip")],
            rows: [
                DataTable.Row(id: "s", header: Text(verbatim: "S"), cells: [
                    Text(verbatim: "91 cm"), Text(verbatim: "76 cm"), Text(verbatim: "96 cm")
                ]),
                DataTable.Row(id: "m", header: Text(verbatim: "M"), cells: [
                    Text(verbatim: "96 cm"), Text(verbatim: "81 cm"), nil
                ])
            ],
            highlightedRow: 1,
            units: [Text(verbatim: "cm"), Text(verbatim: "in")],
            unit: $unit
        )
        .frame(width: 300)
    }
}
