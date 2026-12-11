import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The data table: its rows' words, its two layouts, its log and its tokens.
@MainActor
struct DataTableTests {
    static let columns = ["Size", "Chest", "Waist"].map { Text(verbatim: $0) }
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
        let first = AccessibilityWords(
            DataTableLook.rowAccessibility(Self.rows[0], columns: Self.columns, isHighlighted: false, isTappable: false)
        )
        #expect(first.label == "Size: S")
        #expect(first.value == "Chest: 91 cm, Waist: 76 cm")
        #expect(first.inputLabels.isEmpty, "nothing to say to Voice Control where rows can't be tapped")
        let second = DataTableLook.rowAccessibility(
            Self.rows[1],
            columns: Self.columns,
            isHighlighted: true,
            isTappable: true
        )
        #expect(AccessibilityWords(second).value == "Chest: 96 cm")
        #expect(second.traits.contains(.isSelected), "a highlighted row says so, not by colour alone")
        #expect(AccessibilityWords(second).inputLabels == ["M"])
        #expect(second.element == .ignoringParts, "the cells as drawn aren't read twice")
    }

    @Test("A missing cell is empty, and each row is as tall as its tallest cell on either side")
    func cellsAndHeights() {
        #expect(DataTableLook.cell(of: Self.rows[1], column: 2) == nil)
        #expect(DataTableLook.cell(of: Self.rows[1], column: 9) == nil)
        #expect(DataTableLook.cell(of: Self.rows[0], column: 1) == Text(verbatim: "91 cm"))
        let heights: [DataTableLook.Cell: CGFloat] = [
            DataTableLook.Cell(row: 0, column: 0): 20, DataTableLook.Cell(row: 0, column: 2): 34,
            DataTableLook.Cell(row: nil, column: 1): 40
        ]
        #expect(DataTableLook.rowHeight(0, in: heights) == 34)
        #expect(DataTableLook.rowHeight(nil, in: heights) == 40)
        #expect(DataTableLook.rowHeight(5, in: heights) == nil)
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
                isHighlighted: false,
                isTappable: false
            )
            #expect(applied.contains(reading))
        }
    }

    @Test("Its shape is written at debug as it shows and changes, a row tapped and a unit chosen at info, by index")
    func logs() {
        let log = MoleculeLog()
        let events = DataTableEvents(log: log.log)
        events.appeared(DataTableLook.Shape(columns: 3, rows: 2))
        events.changed(DataTableLook.Shape(columns: 3, rows: 4))
        var tapped: [Int] = []
        DataTableLook.tapRow(1, events: events) { tapped.append($0) }
        let unit = HeldValue(0)
        DataTableLook.unitBinding(unit.binding, events: events).wrappedValue = 1
        events.disappeared()
        #expect(tapped == [1])
        #expect(unit.value == 1)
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
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let row = DataTable.Row(
            id: "probe",
            header: MoleculeDirection.probe(MoleculeDirection.red),
            cells: [MoleculeDirection.probe(MoleculeDirection.blue)]
        )
        let table = DataTable(columns: [Text(verbatim: "A"), Text(verbatim: "B")], rows: [row]).frame(width: 300)
        try MoleculeDirection.expect(
            MoleculeDirection.red,
            before: MoleculeDirection.blue,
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
