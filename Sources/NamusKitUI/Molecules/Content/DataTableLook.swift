import NamusKitCore
import SwiftUI

/// What a data table shows of its cells, what VoiceOver hears of its rows, and what its taps and units do: pure value
/// code, which writes only what its caller passes it.
enum DataTableLook {
    /// Where a cell sits: its row, or nil for the titles' row, and its column, from the first.
    struct Cell: Hashable {
        /// The row's index, or nil for the titles' row.
        let row: Int?
        /// The column's index, from the first.
        let column: Int
    }

    /// How many rows and columns a table shows: what the log writes, never a title or a cell.
    struct Shape: Equatable {
        /// The number of columns, the first included.
        let columns: Int
        /// The number of rows, the titles' row left out.
        let rows: Int
    }

    /// What an empty cell shows: a dash, which VoiceOver doesn't read.
    static let emptyCell = "–"

    /// The words of `row`'s cell in `column`, counted from the first column: nil where it's empty or missing.
    static func cell(of row: DataTable.Row, column: Int) -> Text? {
        let index = column - 1
        return row.cells.indices.contains(index) ? row.cells[index] : nil
    }

    /// How tall the cells of `row` are drawn: the tallest cell of that row on either side, as measured in `heights`,
    /// so the first column and the others line up; nil before any is measured.
    static func rowHeight(_ row: Int?, in heights: [Cell: CGFloat]) -> CGFloat? {
        heights.filter { $0.key.row == row }.values.max()
    }

    /// The text role of a cell: the headline for a title or a row's name, else the tokens' cell role; the emphasis
    /// role on a highlighted row or column, so the highlight shows by weight as well as by colour.
    static func textRole(isHeader: Bool, isHighlighted: Bool, tokens: DataTableTokens) -> TextRole {
        if isHeader {
            return .headline
        }
        return isHighlighted ? .emphasis : tokens.resolvedCellTextRole
    }

    /// What VoiceOver hears of the table: a "Table" group, with how many rows it has, whose rows keep their own words.
    static func accessibility(rows: Int) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.kit(tableName)), value: .kit(rowsWords(rows)))
    }

    /// What VoiceOver hears of a row: its name under the first column's title, "Size: M", then each cell under its
    /// column's title, "Chest: 96 cm, Waist: 81 cm", an empty cell left out; "Selected" where it's highlighted; and,
    /// where it can be tapped, the name alone for Voice Control.
    static func rowAccessibility(
        _ row: DataTable.Row,
        columns: [Text],
        isHighlighted: Bool,
        isTappable: Bool
    ) -> ViewAccessibility {
        let cells = columns.indices.dropFirst().compactMap { column in
            cell(of: row, column: column).map { headed($0, under: columns[column]) }
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(name(of: row, columns: columns))),
            value: SpokenList.joined(cells).map(ViewAccessibility.Words.given),
            traits: isHighlighted ? .isSelected : [],
            inputLabels: isTappable ? [.given(row.header)] : []
        )
    }

    /// A row's name under the first column's title, as VoiceOver reads it and a stacked row shows it: "Size: M"; the
    /// name alone in a table with no titles.
    static func name(of row: DataTable.Row, columns: [Text]) -> Text {
        columns.first.map { headed(row.header, under: $0) } ?? row.header
    }

    /// A cell's words under its column's title, as VoiceOver reads them and a stacked row shows them: "Chest: 96 cm".
    static func headed(_ words: Text, under title: Text) -> Text {
        Text(
            "\(title): \(words)",
            bundle: #bundle,
            comment: """
                How VoiceOver reads one cell of a table, such as a size chart: the column's title, then what the cell \
                holds, such as Chest: 96 cm.
                """
        )
    }

    /// What a tap on a row does: writes it, by the row's index, then runs `onRowTap`.
    static func tapRow(_ index: Int, events: DataTableEvents, onRowTap: (Int) -> Void) {
        events.rowTapped(index: index)
        onRowTap(index)
    }

    /// The units picker's binding: a unit the person picks is written, by its index, then set on `unit`; what the app
    /// sets is read as it is.
    static func unitBinding(_ unit: Binding<Int>, events: DataTableEvents) -> Binding<Int> {
        Binding {
            unit.wrappedValue
        } set: { index in
            events.unitChanged(index: index)
            unit.wrappedValue = index
        }
    }

    /// "Table": the name VoiceOver reads for a table's group of rows.
    static var tableName: LocalizedStringResource {
        LocalizedStringResource(
            "data-table.name",
            defaultValue: "Table",
            bundle: #bundle,
            comment: "A noun: what VoiceOver calls a table of rows and columns, such as a size chart, as it reaches it."
        )
    }

    /// "Units": the name of the picker that switches a table's units.
    static var unitsName: LocalizedStringResource {
        LocalizedStringResource(
            "Units",
            bundle: #bundle,
            comment: "The name of the choice over a table, such as a size chart, between units such as cm and inches."
        )
    }

    /// "3 rows": how many rows a table has, in the form the language gives that number.
    static func rowsWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) rows",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a table, such as a size chart, read as it reaches it: how many rows of values \
                it has, such as 3 rows. The one form is for a single row.
                """
        )
    }
}

/// What a data table writes to the log, under "ui.data-table": how many rows and columns it shows as it appears and as
/// that changes, each row tapped and each unit chosen, by index. Never a title or a cell.
struct DataTableEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.data-table"

    /// Events written to `log`, under the data table's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The table appeared, showing `shape`.
    func appeared(_ shape: DataTableLook.Shape) {
        log.debug("shown rows=\(shape.rows) columns=\(shape.columns)")
    }

    /// How many rows or columns it shows changed to `shape`.
    func changed(_ shape: DataTableLook.Shape) {
        log.debug("changed rows=\(shape.rows) columns=\(shape.columns)")
    }

    /// The table went.
    func disappeared() {
        log.debug("disappeared")
    }

    /// A person tapped the row at `index`.
    func rowTapped(index: Int) {
        log.info("rowTapped index=\(index)")
    }

    /// A person chose the unit at `index`.
    func unitChanged(index: Int) {
        log.info("unitChanged index=\(index)")
    }
}
