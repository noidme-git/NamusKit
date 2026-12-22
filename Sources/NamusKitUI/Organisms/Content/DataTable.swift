import NamusKitCore
import SwiftUI

/// A table that works on a phone: a size chart in centimetres or inches, a comparison, a table of matches or of
/// specifications. Its first column stays put while the rest scroll sideways, so each row keeps its name in view.
///
/// ```swift
/// @State private var unit = "cm"
///
/// DataTable(
///     columns: [
///         DataTable.Column(id: "size", title: Text("Size")),
///         DataTable.Column(id: "chest", title: Text("Chest")),
///         DataTable.Column(id: "waist", title: Text("Waist"))
///     ],
///     rows: chart.rows(in: unit == "cm" ? .centimeters : .inches).map { row in
///         DataTable.Row(id: row.size, header: Text(row.size), cells: row.values.map { Text($0) })
///     },
///     highlightedRow: chart.index(of: recommendedSize),
///     units: [
///         DataTable.UnitOption(id: "cm", title: Text("cm")),
///         DataTable.UnitOption(id: "in", title: Text("in"))
///     ],
///     unit: $unit
/// )
/// ```
///
/// SwiftUI's `Table` shows only its first column at a phone's width, so this draws its own: the first column, the
/// rows' names under the first column's title, beside the other columns, which scroll sideways together under their
/// titles. Every column is as wide as its widest cell, and each row as tall as its tallest cell on either side, so the
/// two sides line up. At the accessibility text sizes the table becomes its rows, one under another, each with its
/// name, then each cell under the last with its column's title, "Chest: 96 cm", so nothing scrolls sideways and every
/// word wraps. A row or a column the app highlights, such as the person's size, is drawn on the theme's selected
/// surface in the tokens' tone, its quiet colour, edged in the tone where the theme outlines selection, with heavier
/// words; VoiceOver says a highlighted row is selected and a highlighted column's cells highlighted, so neither shows
/// by colour alone. A row the app sets apart with its `emphasis`, such as an attribute whose values differ in a
/// comparison, draws its cells in the same heavier words, on no surface, and VoiceOver reads the app's words for it
/// after the row's name. A cell the app leaves empty shows a dash. With more than one unit, a segmented picker over the
/// table switches them; the app gives the rows in the chosen unit, since the kit never converts a value. Columns, rows
/// and units each keep their identity, so a column the app inserts, such as "Hip" before "Waist", comes in as a new
/// column, and the columns after it keep their own cells and heights. The table
/// doesn't scroll up and down itself: the screen around it does, so in a long table the column titles scroll away with
/// the rows.
///
/// A column can show a picture over its title, such as the product a comparison's column holds, a square of the
/// tokens' side. Where the app gives `onColumnRemove`, each column after the first has a button beside its title that
/// removes it; the app takes the column away. Stacked, a table with pictures or with columns to remove starts with
/// its columns' heads, one under another, each with its picture, title and remove button, before the rows.
///
/// - States: a highlighted row or column; rows set apart; scrolled sideways; stacked at the accessibility text sizes;
///   each unit; empty cells; columns with pictures; columns people can remove.
/// - Interactions: scroll sideways; tap a row, when the app gives `onRowTap`; switch units; remove a column, when the
///   app gives `onColumnRemove`.
///
/// VoiceOver reads the table as a "Table" group with how many rows it has, then row by row, each with its headers:
/// "Size: M", then "Chest: 96 cm, Waist: 81 cm", with "highlighted" after a cell in a highlighted column, "Selected"
/// for a highlighted row, and the app's words after the name of a row it sets apart; the titles, the pictures and the
/// cells as drawn are left out, so nothing is read twice, and an empty cell isn't read. A row people can tap is a
/// button, one stop for the keyboard with the theme's focus ring round its name, taking taps over at least
/// ``HitArea/minimumSize``; Voice Control answers to its name. A press anywhere on the row dims all of it. A column's
/// remove button is a button of its own, named "Remove" and the column's title, which Voice Control and the keyboard
/// reach, and VoiceOver reads before the rows, as the titles' row and the stacked heads come before them.
/// It writes to the log under "ui.data-table": at debug, how many rows and columns it shows as it appears and as that
/// changes; at info, each row tapped, each unit chosen and each column removed, by index. Never a title or a cell.
///
/// Don't use it for a list of things people open: those are rows. Don't put more than a few words in a cell: below the
/// accessibility sizes a cell doesn't wrap, so a long one makes a wide column.
///
/// - Made of: the cells' words in text roles, each line with a ``TextMarkRoom`` above and below it and, stacked, a
///   ``TextMarkLineSpacing`` between its wrapped lines, a ``Separator`` under each row, the highlight on the theme's
///   selected surface, a segmented `Picker` for the units, a ``LoadedImage`` for a column's picture and an
///   ``IconButton`` that removes a column, from ``DataTableTokens``.
/// - Used by: ``ComparisonTable``, and an app's size guides, comparisons, plan details and specifications.
public struct DataTable: View {
    private let columns: [Column]
    private let rows: [Row]
    private let highlightedRow: Int?
    private let highlightedColumn: Int?
    private let units: [UnitOption]
    private let unit: Binding<String>
    private let onRowTap: ((Int) -> Void)?
    private let onColumnRemove: ((Int) -> Void)?

    /// Creates a table.
    ///
    /// - Parameters:
    ///   - columns: The columns, the first column's first, such as "Size", "Chest" and "Waist", each with an identity
    ///     of its own.
    ///   - rows: The rows, in order.
    ///   - highlightedRow: The index of a row to highlight, such as the person's size; none by default.
    ///   - highlightedColumn: The index of a column to highlight, counted from the first; none by default.
    ///   - units: The units the app can show the rows in, such as "cm" and "in"; with fewer than two, the default, no
    ///     picker shows.
    ///   - unit: The identity of the unit the rows are in; none by default, for a table without units.
    ///   - onRowTap: What a tap on a row does, given its index; nil, the default, for rows people only read.
    ///   - onColumnRemove: What removing a column does, given its index counted from the first: the app takes the
    ///     column away. Each column after the first then has a remove button. Nil, the default, for columns people
    ///     keep.
    public init(
        columns: [Column],
        rows: [Row],
        highlightedRow: Int? = nil,
        highlightedColumn: Int? = nil,
        units: [UnitOption] = [],
        unit: Binding<String> = .constant(""),
        onRowTap: ((Int) -> Void)? = nil,
        onColumnRemove: ((Int) -> Void)? = nil
    ) {
        self.columns = columns
        self.rows = rows
        self.highlightedRow = highlightedRow
        self.highlightedColumn = highlightedColumn
        self.units = units
        self.unit = unit
        self.onRowTap = onRowTap
        self.onColumnRemove = onColumnRemove
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var cellHeights = DataTableLook.CellHeights()
    @State private var pressedRow: Int?

    /// The units' picker over the table.
    public var body: some View {
        let shape = DataTableLook.Shape(columns: columns.count, rows: rows.count)
        let layout = DataTableLook.Layout(rowIDs: rows.map(\.id), columnIDs: columns.map(\.id))
        let events = DataTableEvents(log: log)
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            if units.count > 1 {
                Picker(selection: DataTableLook.unitBinding(unit, units: units, events: events)) {
                    ForEach(units) { option in
                        option.title.tag(option.id)
                    }
                } label: {
                    Text(DataTableLook.unitsName)
                }
                .pickerStyle(.segmented)
            }
            Group {
                if theme.stacksContent {
                    stackedRows(events: events)
                } else {
                    let tallest = cellHeights.tallest
                    HStack(alignment: .top, spacing: 0) {
                        firstColumn(tallest: tallest, events: events)
                        ScrollView(.horizontal) {
                            otherColumns(tallest: tallest, events: events)
                        }
                        .viewAccessibility(DataTableLook.columnsAccessibility(removesColumns: onColumnRemove != nil))
                    }
                }
            }
            .viewAccessibility(DataTableLook.accessibility(rows: rows.count))
        }
        .logsShowing(shape, as: DataTableEvents.self)
        .onChange(of: layout) { _, layout in
            cellHeights = cellHeights.kept(in: layout)
            pressedRow = nil
        }
    }

    /// The first column: its title over the rows' names, which VoiceOver reads row by row with every header; each
    /// row as tall as its `tallest` cell.
    private func firstColumn(tallest: [String?: CGFloat], events: DataTableEvents) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                title(at: 0, tallest: tallest, events: events)
                    .viewAccessibility(.hidden)
            }
            ForEach(rows.enumerated(), id: \.element.id) { index, row in
                GridRow {
                    readable(
                        cell(row.header, row: index, column: 0, tallest: tallest),
                        row: row,
                        at: index,
                        events: events
                    )
                }
            }
        }
        .fixedSize()
    }

    /// At the accessibility text sizes, each row on its own, the width of the table: its name, then each cell under
    /// the last with its column's title, so nothing scrolls sideways and every word wraps.
    private func stackedRows(events: DataTableEvents) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if DataTableLook.showsHeads(columns: columns, removesColumns: onColumnRemove != nil) {
                // Each column's head, before the rows, across the table: the rows read its title.
                ForEach(columns.enumerated().dropFirst(), id: \.element.id) { position, column in
                    DataTableColumnHead(
                        column: column,
                        placement: .stacked,
                        partsAccessibility: .hidden,
                        remove: removal(at: position, events: events)
                    )
                    .modifier(DataTableStackedFrame(isHighlighted: position == highlightedColumn))
                }
            }
            ForEach(rows.enumerated(), id: \.element.id) { index, row in
                readable(stackedRow(row, at: index), row: row, at: index, events: events)
            }
        }
    }

    /// One row at the accessibility text sizes: "Size: M", then "Chest: 96 cm" and the rest, a line or more each.
    private func stackedRow(_ row: Row, at index: Int) -> some View {
        let tokens = theme.components.dataTable
        let isHighlighted = index == highlightedRow
        // Each line keeps its own room above and below, and its title's and value's wrapped lines keep room between
        // them, so one line's marks never reach the next line's.
        let lines = VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            DataTableLook.name(of: row, columns: columns)
                .textRole(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .textMarkRoom(.vertical)
            ForEach(columns.enumerated().dropFirst(), id: \.element.id) { position, column in
                let words = DataTableLook.cell(of: row, column: position) ?? Text(verbatim: DataTableLook.emptyCell)
                DataTableLook.headed(words, under: column.title)
                    .textRole(DataTableLook.textRole(
                        isHeader: false,
                        isEmphasized: isEmphasized(row: index, column: position),
                        tokens: tokens
                    ))
                    .fixedSize(horizontal: false, vertical: true)
                    .textMarkRoom(.vertical)
            }
        }
        .textMarkLineSpacing()
        return lines.modifier(DataTableStackedFrame(isHighlighted: isHighlighted))
    }

    /// `content`, the part of a row VoiceOver reads it by, its name or, stacked, the whole row, read with the row's
    /// headers and cells: a button where rows can be tapped, the row's one stop for the keyboard.
    private func readable(_ content: some View, row: Row, at index: Int, events: DataTableEvents) -> some View {
        pressable(content, row: index, column: 0, events: events)
            .viewAccessibility(DataTableLook.rowAccessibility(
                row,
                columns: columns,
                highlightedColumn: highlightedColumn,
                isHighlighted: index == highlightedRow,
                isTappable: onRowTap != nil
            ))
    }

    /// `content`, the part in `column` of the row at `index`: where rows can be tapped, a button that taps the row
    /// and dims with the rest of the row while any part of it is pressed, which takes keyboard focus only where
    /// ``DataTableLook/isFocusable(column:)`` says so, so the row is one stop; else just the part.
    @ViewBuilder
    private func pressable(_ content: some View, row index: Int, column: Int, events: DataTableEvents) -> some View {
        if let onRowTap {
            let button = Button {
                DataTableLook.tapRow(index, events: events, onRowTap: onRowTap)
            } label: {
                content
                    .pressResponse(isPressed: pressedRow == index, settles: false)
            }
            .buttonStyle(DataTableRowButtonStyle(row: index, pressedRow: $pressedRow))
            if DataTableLook.isFocusable(column: column) {
                button
            } else {
                button.focusable(false)
            }
        } else {
            content
        }
    }

    /// The columns after the first, under their titles, which scroll sideways together; each row as tall as its
    /// `tallest` cell.
    private func otherColumns(tallest: [String?: CGFloat], events: DataTableEvents) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(columns.enumerated().dropFirst(), id: \.element.id) { position, _ in
                    title(at: position, tallest: tallest, events: events)
                }
            }
            ForEach(rows.enumerated(), id: \.element.id) { index, row in
                GridRow {
                    ForEach(columns.enumerated().dropFirst(), id: \.element.id) { position, _ in
                        let words = DataTableLook.cell(of: row, column: position)
                        pressable(
                            cell(words, row: index, column: position, tallest: tallest),
                            row: index,
                            column: position,
                            events: events
                        )
                        .viewAccessibility(DataTableLook.partsAccessibility(removesColumns: onColumnRemove != nil))
                    }
                }
            }
        }
        .fixedSize()
    }

    /// One cell, in the row at `index`, or the titles' row where it's nil, and in the column at `column`: its words, or
    /// a dash where it's empty, padded, as tall as its row's `tallest` cell on either side, on the highlight where its
    /// row or column has one, over the separator under its row. A title or a row's name is a header. Its height is
    /// kept by its row's and its column's identities.
    private func cell(_ words: Text?, row index: Int?, column: Int, tallest: [String?: CGFloat]) -> some View {
        let isHeader = index == nil || column == 0
        let role = DataTableLook.textRole(
            isHeader: isHeader,
            isEmphasized: isEmphasized(row: index, column: column),
            tokens: theme.components.dataTable
        )
        return (words ?? Text(verbatim: DataTableLook.emptyCell))
            .textRole(role)
            .fixedSize()
            .modifier(cellFrame(row: index, column: column, tallest: tallest))
    }

    /// Whether the cell in the row at `index`, or the titles' row where it's nil, and in the column at `column` is on
    /// the highlight: its row's or its column's.
    private func isHighlighted(row index: Int?, column: Int) -> Bool {
        index.map { $0 == highlightedRow } == true || column == highlightedColumn
    }

    /// Whether the cell in the row at `index`, or the titles' row where it's nil, and in the column at `column` is in
    /// the emphasis role: on the highlight, or in a row the app sets apart, which has no surface of its own.
    private func isEmphasized(row index: Int?, column: Int) -> Bool {
        isHighlighted(row: index, column: column) || index.map { rows[$0].emphasis != nil } == true
    }

    /// The title of the column at `position`, in the titles' row: its words, or, where the column has a picture or can
    /// be removed, its head, framed as a cell; a dash for a table with no columns.
    @ViewBuilder
    private func title(at position: Int, tallest: [String?: CGFloat], events: DataTableEvents) -> some View {
        let removesColumns = onColumnRemove != nil
        if columns.indices.contains(position),
           DataTableLook.hasHead(columns[position], at: position, removesColumns: removesColumns) {
            let head = DataTableColumnHead(
                column: columns[position],
                placement: .titlesRow,
                partsAccessibility: DataTableLook.partsAccessibility(removesColumns: removesColumns),
                remove: removal(at: position, events: events)
            )
            head.modifier(cellFrame(row: nil, column: position, tallest: tallest))
        } else {
            let words = columns.indices.contains(position) ? columns[position].title : nil
            cell(words, row: nil, column: position, tallest: tallest)
        }
    }

    /// The button that removes the column at `position`, where the table removes columns: it writes the removal and
    /// tells the app; nil for the first column, or where the app keeps its columns.
    private func removal(at position: Int, events: DataTableEvents) -> (() -> Void)? {
        guard let onColumnRemove, DataTableLook.isRemovable(column: position, removesColumns: true) else { return nil }
        return { DataTableLook.removeColumn(position, events: events, onColumnRemove: onColumnRemove) }
    }

    /// How the cell in the row at `index`, or the titles' row where it's nil, and in the column at `column` is framed:
    /// kept by its row's and its column's identities, as tall as its row's `tallest` cell, on the highlight where its
    /// row or column has one.
    private func cellFrame(row index: Int?, column: Int, tallest: [String?: CGFloat]) -> DataTableCellFrame {
        let position = DataTableLook.Cell(
            row: index.map { rows[$0].id },
            column: columns.indices.contains(column) ? columns[column].id : nil
        )
        return DataTableCellFrame(
            position: position,
            rowHeight: tallest[position.row],
            isHighlighted: isHighlighted(row: index, column: column),
            heights: $cellHeights
        )
    }
}

#Preview("Data table") {
    @Previewable @State var unit = "cm"
    ThemesPreview {
        DataTable(
            columns: ["Size", "Chest", "Waist", "Hip"].map { DataTable.Column(id: $0, title: Text(verbatim: $0)) },
            rows: [
                DataTable.Row(id: "s", header: Text(verbatim: "S"), cells: [
                    Text(verbatim: "91 cm"), Text(verbatim: "76 cm"), Text(verbatim: "96 cm")
                ]),
                DataTable.Row(id: "m", header: Text(verbatim: "M"), cells: [
                    Text(verbatim: "96 cm"), Text(verbatim: "81 cm"), nil
                ])
            ],
            highlightedRow: 1,
            highlightedColumn: 2,
            units: ["cm", "in"].map { DataTable.UnitOption(id: $0, title: Text(verbatim: $0)) },
            unit: $unit
        ) { _ in }
        .frame(width: 300)
    }
}
