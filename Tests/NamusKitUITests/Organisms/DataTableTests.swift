import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The data table: its rows' words, its two layouts, its log and its tokens.
@MainActor
struct DataTableTests {
    static let columns = ["Size", "Chest", "Waist"].map { DataTable.Column(id: $0, title: Text(verbatim: $0)) }
    /// Two columns, "A" and "B", for a table of one probe row.
    static let probeColumns = ["A", "B"].map { DataTable.Column(id: $0, title: Text(verbatim: $0)) }
    static let rows = [
        DataTable.Row(id: "s", header: Text(verbatim: "S"), cells: [Text(verbatim: "91 cm"), Text(verbatim: "76 cm")]),
        DataTable.Row(id: "m", header: Text(verbatim: "M"), cells: [Text(verbatim: "96 cm"), nil])
    ]

    @Test("The table is a Table group with how many rows it has")
    func tableWords() {
        let table = DataTableLook.accessibility(rows: 2)
        #expect(table.element == .container)
        #expect(table.englishLabel == "Table")
        #expect(table.englishValue == "2 rows")
    }

    @Test("A row reads its name under the first title, then each cell under its title, an empty one left out")
    func rowWords() {
        let first = AccessibilityWords(DataTableLook.rowAccessibility(
            Self.rows[0],
            columns: Self.columns,
            highlightedColumn: nil,
            isHighlighted: false,
            isTappable: false
        ))
        #expect(first.label == "Size: S")
        #expect(first.value == "Chest: 91 cm, Waist: 76 cm")
        #expect(first.inputLabels.isEmpty, "nothing to say to Voice Control where rows can't be tapped")
        let second = DataTableLook.rowAccessibility(
            Self.rows[1],
            columns: Self.columns,
            highlightedColumn: nil,
            isHighlighted: true,
            isTappable: true
        )
        #expect(AccessibilityWords(second).value == "Chest: 96 cm")
        #expect(second.traits.contains(.isSelected), "a highlighted row says so, not by colour alone")
        #expect(AccessibilityWords(second).inputLabels == ["M"])
        #expect(second.element == .ignoringParts, "the cells as drawn aren't read twice")
    }

    /// Heights measured for the size chart's rows "s" and "m" and its titles, in its three columns.
    static var measured: DataTableLook.CellHeights {
        var heights = DataTableLook.CellHeights()
        heights.measured(20, at: DataTableLook.Cell(row: "s", column: "Size"))
        heights.measured(34, at: DataTableLook.Cell(row: "s", column: "Waist"))
        heights.measured(22, at: DataTableLook.Cell(row: "m", column: "Chest"))
        heights.measured(40, at: DataTableLook.Cell(row: nil, column: "Chest"))
        return heights
    }

    @Test("A missing cell is empty, and each row is as tall as its tallest cell on either side")
    func cellsAndHeights() {
        #expect(DataTableLook.cell(of: Self.rows[1], column: 2) == nil)
        #expect(DataTableLook.cell(of: Self.rows[1], column: 9) == nil)
        #expect(DataTableLook.cell(of: Self.rows[0], column: 1) == Text(verbatim: "91 cm"))
        let tallest = Self.measured.tallest
        #expect(tallest["s"] == 34)
        #expect(tallest["m"] == 22)
        #expect(tallest[String?.none] == 40)
        #expect(tallest["l"] == nil, "a row not yet measured")
        var remeasured = Self.measured
        remeasured.measured(18, at: DataTableLook.Cell(row: "s", column: "Waist"))
        #expect(remeasured.tallest["s"] == 20, "a cell measured again replaces its height")
    }

    @Test("A column or a row gone takes its cells' heights with it; the cells still drawn keep theirs")
    func heightsFollowTheLayout() {
        let all = ["Size", "Chest", "Waist"]
        let sameLayout = Self.measured.kept(in: DataTableLook.Layout(rowIDs: ["s", "m"], columnIDs: all))
        #expect(sameLayout == Self.measured)
        // The tall cell was in the third column: without it, row "s" is as tall as its name.
        let columnGone = Self.measured.kept(in: DataTableLook.Layout(rowIDs: ["s", "m"], columnIDs: ["Size", "Chest"]))
            .tallest
        #expect(columnGone["s"] == 20)
        #expect(columnGone["m"] == 22)
        #expect(columnGone[String?.none] == 40, "the titles' row stays")
        let rowGone = Self.measured.kept(in: DataTableLook.Layout(rowIDs: ["m"], columnIDs: all)).tallest
        #expect(rowGone["s"] == nil)
        #expect(rowGone["m"] == 22)
        let moved = Self.measured.kept(in: DataTableLook.Layout(rowIDs: ["m", "s"], columnIDs: all))
        #expect(moved == Self.measured, "a row that moves keeps its heights, by its identity")
    }

    @Test("A column inserted before another takes none of its cells' heights; the columns after it keep theirs")
    func insertedColumnTakesNoHeights() {
        // The app inserts "Hip" before "Waist": the third column is now Hip, but Waist's tall cell is still Waist's.
        let layout = DataTableLook.Layout(rowIDs: ["s", "m"], columnIDs: ["Size", "Chest", "Hip", "Waist"])
        let inserted = Self.measured.kept(in: layout)
        #expect(inserted[DataTableLook.Cell(row: "s", column: "Hip")] == nil, "the new column is measured afresh")
        #expect(inserted[DataTableLook.Cell(row: "s", column: "Waist")] == 34, "Waist keeps its own cell's height")
        #expect(inserted == Self.measured, "every cell still drawn keeps its height, wherever its column sits")
    }

    @Test("A table with no titles keeps its rows' names' heights until it gains titles")
    func untitledFirstColumn() {
        var heights = DataTableLook.CellHeights()
        heights.measured(20, at: DataTableLook.Cell(row: "s", column: nil))
        #expect(heights.kept(in: DataTableLook.Layout(rowIDs: ["s"], columnIDs: [])) == heights)
        let titled = heights.kept(in: DataTableLook.Layout(rowIDs: ["s"], columnIDs: ["Size"]))
        #expect(titled[DataTableLook.Cell(row: "s", column: nil)] == nil, "the first column has an identity now")
    }

    @Test("Titles are headlines; a highlighted cell is emphasized; the rest in the tokens' role")
    func roles() {
        let tokens = DataTableTokens()
        #expect(DataTableLook.textRole(isHeader: true, isHighlighted: true, tokens: tokens) == .headline)
        #expect(DataTableLook.textRole(isHeader: false, isHighlighted: true, tokens: tokens) == .emphasis)
        #expect(DataTableLook.textRole(isHeader: false, isHighlighted: false, tokens: tokens) == .body)
        let custom = DataTableTokens(cellTextRole: .secondary)
        #expect(DataTableLook.textRole(isHeader: false, isHighlighted: false, tokens: custom) == .secondary)
    }

    @Test("Drawn, each row applies its reading, a button with the focus ring where rows can be tapped")
    func drawn() {
        let table = DataTable(columns: Self.columns, rows: Self.rows, highlightedRow: 1) { _ in }
        let applied = AppliedAccessibilityReading.values(in: table.frame(width: 320))
        #expect(applied.contains(DataTableLook.accessibility(rows: 2)))
        for (index, row) in Self.rows.enumerated() {
            let reading = DataTableLook.rowAccessibility(
                row,
                columns: Self.columns,
                highlightedColumn: nil,
                isHighlighted: index == 1,
                isTappable: true
            )
            #expect(applied.contains(reading), "row \(index)")
        }
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("At the accessibility sizes the rows stack, and read just as the grid's rows do")
    func stacked() {
        let table = DataTable(columns: Self.columns, rows: Self.rows)
            .frame(width: 320)
            .environment(\.dynamicTypeSize, .accessibility3)
        let applied = AppliedAccessibilityReading.values(in: table)
        #expect(applied.contains(DataTableLook.accessibility(rows: 2)))
        for row in Self.rows {
            let reading = DataTableLook.rowAccessibility(
                row,
                columns: Self.columns,
                highlightedColumn: nil,
                isHighlighted: false,
                isTappable: false
            )
            #expect(applied.contains(reading))
        }
    }

    @Test("Each cell of a row people can tap is a button on that row, so a press anywhere dims all of it; none without")
    func tappableCells() {
        func buttons(_ table: DataTable) -> Int {
            AppliedAccessibilityReading.values(in: table.frame(width: 320))
                .filter { $0 == ButtonChromeLook.labelAccessibility }
                .count
        }
        let cells = Self.rows.count * Self.columns.count
        #expect(buttons(DataTable(columns: Self.columns, rows: Self.rows) { _ in }) == cells)
        #expect(buttons(DataTable(columns: Self.columns, rows: Self.rows)) == 0, "nothing to tap without onRowTap")
    }

    @Test("Only a tappable row's name takes keyboard focus, so each row is one stop; its other cells tap without one")
    func focusableColumns() {
        #expect(DataTableLook.isFocusable(column: 0), "the name, the row's one stop")
        for column in 1..<Self.columns.count {
            #expect(DataTableLook.isFocusable(column: column) == false, "column \(column)")
        }
    }

    @Test("A row stays pressed while any of its parts is, and is let go only by the part that pressed it last")
    func pressedRow() {
        #expect(DataTableLook.pressedRow(after: nil, row: 2, isPressed: true) == 2)
        #expect(DataTableLook.pressedRow(after: 2, row: 2, isPressed: false) == nil)
        #expect(DataTableLook.pressedRow(after: 1, row: 2, isPressed: true) == 2, "a new press moves to its row")
        #expect(DataTableLook.pressedRow(after: 3, row: 2, isPressed: false) == 3, "another row pressed since stays")
    }

    /// The rows, top first, with a pixel that shows `colour`.
    static func rows(of colour: SRGBColor, in pixels: Pixels) throws -> ClosedRange<Int> {
        let rows = (0..<pixels.height).filter { row in
            (0..<pixels.width).contains { column in pixels.shows(colour, column: column, row: row) }
        }
        let first = try #require(rows.first, "the part draws")
        let last = try #require(rows.last)
        return first...last
    }

    @Test(
        "A cell sits beside its row's name below the accessibility sizes, and under it, as its own line, at them",
        arguments: [DynamicTypeSize.large, .accessibility3]
    )
    func stacksAtAccessibilitySizes(textSize: DynamicTypeSize) throws {
        let row = DataTable.Row(
            id: "probe",
            header: ComponentDirection.probe(ComponentDirection.red),
            cells: [ComponentDirection.probe(ComponentDirection.blue)]
        )
        let table = DataTable(columns: Self.probeColumns, rows: [row])
            .frame(width: 320)
            .environment(\.dynamicTypeSize, textSize)
        let pixels = try ComponentDirection.draw(table, in: .solid, direction: .leftToRight)
        let name = try Self.rows(of: ComponentDirection.red, in: pixels)
        let cell = try Self.rows(of: ComponentDirection.blue, in: pixels)
        if textSize.isAccessibilitySize {
            #expect(cell.lowerBound > name.upperBound, "the cell's line is under the name's: \(name), \(cell)")
        } else {
            #expect(name.overlaps(cell), "the cell is on the name's row: \(name), \(cell)")
        }
    }

    @Test("Its shape is written at debug as it shows and changes, a row tapped and a unit chosen at info, by index")
    func logs() {
        let log = ComponentLog()
        let events = DataTableEvents(log: log.log)
        events.appeared(DataTableLook.Shape(columns: 3, rows: 2))
        events.changed(DataTableLook.Shape(columns: 3, rows: 4))
        var tapped: [Int] = []
        DataTableLook.tapRow(1, events: events) { tapped.append($0) }
        let units = ["cm", "in"].map { DataTable.UnitOption(id: $0, title: Text(verbatim: $0)) }
        let unit = HeldValue("cm")
        DataTableLook.unitBinding(unit.binding, units: units, events: events).wrappedValue = "in"
        events.disappeared()
        #expect(tapped == [1])
        #expect(unit.value == "in")
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "shown rows=2 columns=3"),
            LogCoverageTests.Written(.debug, "changed rows=4 columns=3"),
            LogCoverageTests.Written(.info, "rowTapped index=1"),
            LogCoverageTests.Written(.info, "unitChanged index=1"),
            LogCoverageTests.Written(.debug, "disappeared")
        ])
        #expect(String(localized: DataTableLook.unitsName) == "Units")
    }

    @Test(
        "The rows' names lead the cells: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let row = DataTable.Row(
            id: "probe",
            header: ComponentDirection.probe(ComponentDirection.red),
            cells: [ComponentDirection.probe(ComponentDirection.blue)]
        )
        let table = DataTable(columns: Self.probeColumns, rows: [row]).frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: table,
            family: family,
            direction: direction
        )
    }

    @Test("Its tokens set the highlight's tone, the cells' role and their padding, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = DataTableTokens()
        #expect(standard.resolvedHighlightTone == .accent)
        #expect(standard.resolvedCellTextRole == .body)
        #expect(standard.cellPadding(in: theme) > 0)
        let custom = standard.overridden(by: DataTableTokens(highlightTone: .success))
        #expect(custom.resolvedHighlightTone == .success)
        #expect(custom.resolvedCellTextRole == .body)
        #expect(Theme.Components().names(differingFrom: Theme.Components(dataTable: custom)) == ["dataTable"])
    }
}
