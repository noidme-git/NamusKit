import NamusKitCore
import SwiftUI

/// What a data table shows of its cells, what VoiceOver hears of its rows, and what its taps and units do: pure value
/// code, which writes only what its caller passes it.
enum DataTableLook {
    /// Where a cell sits: its row, by the row's identity, or nil for the titles' row, and its column, by the column's
    /// identity, or nil for the first column of a table with no titles. By identity, so a row or a column that moves
    /// keeps the heights its cells were measured at, and one inserted before it takes none of them.
    struct Cell: Hashable {
        /// The row's identity, or nil for the titles' row.
        let row: String?
        /// The column's identity, or nil for the first column of a table with no titles.
        let column: String?
    }

    /// Which rows and columns a table draws: their identities, in order.
    struct Layout: Equatable {
        /// The rows' identities, in order.
        let rowIDs: [String]
        /// The columns' identities, in order, the first included.
        let columnIDs: [String]
    }

    /// The heights a table's cells were measured at, by row, then column, so each row is drawn as tall as its
    /// tallest cell on either side and the first column lines up with the others.
    struct CellHeights: Equatable {
        private var rows: [String?: [String?: CGFloat]] = [:]

        /// The height `cell` was measured at; nil before it is.
        subscript(cell: Cell) -> CGFloat? {
            rows[cell.row]?[cell.column]
        }

        /// Notes that `cell` was measured at `height`.
        mutating func measured(_ height: CGFloat, at cell: Cell) {
            rows[cell.row, default: [:]][cell.column] = height
        }

        /// The tallest cell of each row, by the row's identity, or nil for the titles' row: worked out once for a
        /// whole drawing, so each cell looks its row's up rather than going through every cell.
        var tallest: [String?: CGFloat] {
            rows.compactMapValues { $0.values.max() }
        }

        /// These heights, kept only for the cells `layout` still draws: its rows and the titles' row, in the columns
        /// it still has, by their identities. A row or a column gone takes its cells' heights with it, so no row stays
        /// taller than its cells; a cell still drawn keeps its height, which it measures again only when that changes,
        /// wherever its column now sits.
        func kept(in layout: Layout) -> CellHeights {
            let rowIDs = Set(layout.rowIDs)
            let columnIDs = Set(layout.columnIDs)
            var kept = CellHeights()
            for (row, columns) in rows where row.map(rowIDs.contains) ?? true {
                let inLayout = columns.filter { column, _ in column.map(columnIDs.contains) ?? columnIDs.isEmpty }
                if !inLayout.isEmpty {
                    kept.rows[row] = inLayout
                }
            }
            return kept
        }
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

    /// The surface a highlighted row or column is drawn on: the background, the plainest surface of the content layer,
    /// selected in `tone`. So it takes the tone's quiet colour, and an edge in the tone where the theme outlines
    /// selection, as the outlined and high-contrast families and Differentiate Without Color do; in no family does it
    /// cast a shadow over the next cell or answer touch as a control does.
    static func highlight(tone: Tone) -> SurfaceRequest {
        SurfaceRequest(role: .background, isSelected: true, selectedTone: tone)
    }

    /// The row a table dims as pressed, `current`, once a part of the row at `row` is pressed or let go,
    /// `isPressed`: that row while it's pressed; none once it's let go, unless another row was pressed since.
    static func pressedRow(after current: Int?, row: Int, isPressed: Bool) -> Int? {
        if isPressed {
            return row
        }
        return current == row ? nil : current
    }

    /// Whether the button on a tappable row's part in `column`, counted from the first, takes keyboard focus: only
    /// the row's name, in the first column, or the whole row where rows stack, so each row is one stop as people move
    /// through the table with the keyboard, with the focus ring round its name. The cells after it stay buttons that
    /// tap and dim the row, out of the focus order as they are out of what VoiceOver reads.
    static func isFocusable(column: Int) -> Bool {
        column == 0
    }

    /// The text role of a cell: the headline for a title or a row's name, else the tokens' cell role; the emphasis
    /// role where it's emphasized, on a highlighted row or column, so the highlight shows by weight as well as by
    /// colour, or in a row the app sets apart.
    static func textRole(isHeader: Bool, isEmphasized: Bool, tokens: DataTableTokens) -> TextRole {
        if isHeader {
            return .headline
        }
        return isEmphasized ? .emphasis : tokens.resolvedCellTextRole
    }

    /// What VoiceOver hears of the table: a "Table" group, with how many rows it has, whose rows keep their own words.
    static func accessibility(rows: Int) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.kit(tableName)), value: .kit(rowsWords(rows)))
    }

    /// What VoiceOver hears of a row: its name under the first column's title, "Size: M", then the app's words for what
    /// sets the row apart, where it gives them, then each cell under its column's title, "Chest: 96 cm, Waist: 81 cm",
    /// an empty cell left out; "highlighted" after the cell, or the name, in `highlightedColumn`; "Selected" where the
    /// row is highlighted; and, where it can be tapped, the name alone for Voice Control.
    static func rowAccessibility(
        _ row: DataTable.Row,
        columns: [DataTable.Column],
        highlightedColumn: Int?,
        isHighlighted: Bool,
        isTappable: Bool
    ) -> ViewAccessibility {
        func marked(_ words: Text, column: Int) -> Text {
            column == highlightedColumn ? highlighted(words) : words
        }
        let cells = columns.indices.dropFirst().compactMap { column in
            cell(of: row, column: column).map { marked(headed($0, under: columns[column].title), column: column) }
        }
        let rowName = marked(name(of: row, columns: columns), column: 0)
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(row.emphasis.flatMap { SpokenList.joined([rowName, $0]) } ?? rowName)),
            value: SpokenList.joined(cells).map(ViewAccessibility.Words.given),
            traits: isHighlighted ? .isSelected : [],
            inputLabels: isTappable ? [.given(row.header)] : []
        )
    }

    /// A row's name under the first column's title, as VoiceOver reads it and a stacked row shows it: "Size: M"; the
    /// name alone in a table with no titles.
    static func name(of row: DataTable.Row, columns: [DataTable.Column]) -> Text {
        columns.first.map { headed(row.header, under: $0.title) } ?? row.header
    }

    /// A cell's words under its column's title, as VoiceOver reads them and a stacked row shows them: "Chest: 96 cm".
    /// Keyed, so another title and value pair can take its own punctuation.
    static func headed(_ words: Text, under title: Text) -> Text {
        Text(
            "data-table.cell \(title) \(words)",
            bundle: #bundle,
            comment: """
                How VoiceOver reads one cell of a table, such as a size chart: the column's title, then what the cell \
                holds, such as Chest: 96 cm.
                """
        )
    }

    /// A cell in a highlighted column as VoiceOver reads it: "Chest: 96 cm, highlighted", so people hear the column
    /// others see by its tint and weight.
    static func highlighted(_ words: Text) -> Text {
        Text(
            "\(words), highlighted",
            bundle: #bundle,
            comment: """
                How VoiceOver reads a cell in a column of a table the app highlights, such as the person's own plan \
                in a comparison: the cell, such as Chest: 96 cm, then that its column is highlighted.
                """
        )
    }

    /// What VoiceOver hears of a column's picture: nothing, since the column's title names what it shows.
    static let pictureAccessibility = ViewAccessibility.hidden

    /// The symbol on a column's remove button.
    static let removeSymbol = "xmark"

    /// The button that removes a column titled `title`: the kit's icon button, named "Remove" and the title, so
    /// VoiceOver and Voice Control tell one column's from another's.
    @MainActor
    static func removeButton(title: Text, action: @escaping () -> Void) -> IconButton {
        IconButton(
            title: KitWords.remove(title),
            systemImage: removeSymbol,
            style: .borderless,
            role: nil,
            action: action
        )
    }

    /// What removing a column does: writes it, by the column's index counted from the first, then runs
    /// `onColumnRemove`, which takes it away.
    static func removeColumn(_ index: Int, events: DataTableEvents, onColumnRemove: (Int) -> Void) {
        events.columnRemoved(index: index)
        onColumnRemove(index)
    }

    /// Whether the column at `position`, counted from the first, has a button that removes it: any after the first,
    /// where the table removes columns, `removesColumns`. The first holds the rows' names, which stay.
    static func isRemovable(column position: Int, removesColumns: Bool) -> Bool {
        removesColumns && position > 0
    }

    /// Whether `column`, at `position`, has a head rather than its title alone: a picture, or a button that removes it.
    static func hasHead(_ column: DataTable.Column, at position: Int, removesColumns: Bool) -> Bool {
        column.image != nil || isRemovable(column: position, removesColumns: removesColumns)
    }

    /// Whether a stacked table starts with its columns' heads: where a column after the first has one, so their
    /// pictures and remove buttons show at the accessibility sizes too. The first column's picture shows only in the
    /// titles' row, as the rows' names carry none.
    static func showsHeads(columns: [DataTable.Column], removesColumns: Bool) -> Bool {
        columns.indices.dropFirst().contains { hasHead(columns[$0], at: $0, removesColumns: removesColumns) }
    }

    /// What VoiceOver hears of the columns after the first, which scroll sideways: nothing, as their rows read them,
    /// where no column can be removed. Where columns can be, a group of their remove buttons, the parts it holds that
    /// aren't skipped, read before the rows beside it, as their titles' row is drawn over them and as a stacked table
    /// starts with the columns' heads; drawn in order, the rows' names, drawn first, would put the buttons after every
    /// row.
    static func columnsAccessibility(removesColumns: Bool) -> ViewAccessibility {
        removesColumns ? ViewAccessibility(element: .container, sortPriority: 1) : .hidden
    }

    /// What VoiceOver hears of each cell and title in the columns that scroll sideways: nothing where they're read
    /// part by part, as ``columnsAccessibility(removesColumns:)`` says where columns can be removed, since the rows
    /// read them; as drawn otherwise, inside the columns VoiceOver skips as a whole.
    static func partsAccessibility(removesColumns: Bool) -> ViewAccessibility {
        removesColumns ? .hidden : ViewAccessibility()
    }

    /// What a tap on a row does: writes it, by the row's index, then runs `onRowTap`.
    static func tapRow(_ index: Int, events: DataTableEvents, onRowTap: (Int) -> Void) {
        events.rowTapped(index: index)
        onRowTap(index)
    }

    /// The units picker's binding: a unit the person picks among `units` is written, by its index, never its
    /// identity, then set on `unit`; what the app sets is read as it is.
    static func unitBinding(
        _ unit: Binding<String>,
        units: [DataTable.UnitOption],
        events: DataTableEvents
    ) -> Binding<String> {
        Binding {
            unit.wrappedValue
        } set: { id in
            if let index = units.firstIndex(where: { $0.id == id }) {
                events.unitChanged(index: index)
            }
            unit.wrappedValue = id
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
/// that changes, each row tapped, each unit chosen and each column removed, by index. Never a title or a cell.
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

    /// A person removed the column at `index`, counted from the first.
    func columnRemoved(index: Int) {
        log.info("columnRemoved index=\(index)")
    }
}
