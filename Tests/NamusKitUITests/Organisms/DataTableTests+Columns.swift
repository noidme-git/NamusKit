import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A data table's columns beyond their titles: a picture over a title, and a button that removes a column, in the grid
/// and stacked at the accessibility sizes.
extension DataTableTests {
    /// The size chart's columns, each with a picture.
    static let picturedColumns = ["Size", "Chest", "Waist"].map { title in
        DataTable.Column(id: title, title: Text(verbatim: title), image: ImageReference(id: title))
    }

    @Test("A column has no picture unless the app gives one, and keeps the one it's given")
    func columnPicture() {
        #expect(Self.columns.allSatisfy { $0.image == nil })
        let pictured = DataTable.Column(id: "plus", title: Text(verbatim: "Plus"), image: ImageReference(id: "p"))
        #expect(pictured.image == ImageReference(id: "p"))
        #expect(DataTableLook.pictureAccessibility.isHidden, "the title names the column; the picture adds nothing")
    }

    @Test("A column's picture is a square of the tokens' side, a large ring's diameter unless the tokens set one")
    func pictureSide() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(DataTableTokens().imageSide(in: theme) == theme.sizes.ringDiameter(.large))
        #expect(DataTableTokens(imageSide: 100).imageSide(in: theme) == (100 * theme.density.scale).rounded())
        let custom = DataTableTokens().overridden(by: DataTableTokens(imageSide: 90))
        #expect(custom.imageSide == 90)
        #expect(Theme.Components().names(differingFrom: Theme.Components(dataTable: custom)) == ["dataTable"])
    }

    @Test("A picture makes the titles' row taller, by as much as the tokens' side grows")
    func picturedTitlesRow() throws {
        func height(_ columns: [DataTable.Column], side: CGFloat? = nil) throws -> Int {
            let table = DataTable(columns: columns, rows: Self.rows)
                .componentTokens(\.dataTable, DataTableTokens(imageSide: side))
                .frame(width: 320)
            return try ComponentDirection.draw(table, in: .solid, direction: .leftToRight).height
        }
        let plain = try height(Self.columns)
        let pictured = try height(Self.picturedColumns)
        let larger = try height(Self.picturedColumns, side: 120)
        #expect(pictured > plain, "the picture sits over the title")
        // Every column has a picture, so every title grows alike and nothing else in the table does: the drawing grows
        // by the side's growth, at the two pixels a point that ComponentDirection draws at.
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let grown = DataTableTokens(imageSide: 120).imageSide(in: theme) - DataTableTokens().imageSide(in: theme)
        #expect(grown > 0)
        #expect(larger - pictured == Int(grown) * 2, "\(larger) - \(pictured), for \(grown) points")
    }

    @Test("Columns after the first can be removed only where the app says what removing does")
    func removableColumns() {
        func removeButtons(_ table: DataTable) -> [String] {
            AppliedAccessibilityReading.values(in: table.frame(width: 320))
                .compactMap { AccessibilityWords($0).label }
                .filter { $0.hasPrefix("Remove") }
        }
        #expect(removeButtons(DataTable(columns: Self.columns, rows: Self.rows)).isEmpty)
        let removable = DataTable(columns: Self.columns, rows: Self.rows, onColumnRemove: { _ in })
        #expect(removeButtons(removable) == ["Remove Chest", "Remove Waist"], "never the rows' names' column")
    }

    @Test("A remove button is the kit's icon button, named Remove and the column's title, as Voice Control answers")
    func removeButtonWords() {
        let button = DataTableLook.removeButton(title: Text(verbatim: "Chest")) {}
        let words = AccessibilityWords(button.accessibility)
        #expect(words.label == "Remove Chest")
        #expect(words.inputLabels == ["Remove Chest"])
        #expect(button.accessibility.activation != nil, "VoiceOver's double tap and Voice Control's Tap remove it")
    }

    @Test("Removing a column tells the app which, by its index from the first, and writes only that index")
    func removing() throws {
        let log = ComponentLog()
        let removed = HeldValue<[Int]>([])
        let table = DataTable(
            columns: Self.columns,
            rows: Self.rows,
            onColumnRemove: { removed.value.append($0) }
        )
        .frame(width: 320)
        .log(log.log)
        let drawn = DrawnAccessibility(table)
        try drawn.activate(named: "Remove Waist")
        #expect(removed.value == [2])
        let own = log.sink.entries
            .filter { $0.category == DataTableEvents.category }
            .map { LogCoverageTests.Written($0) }
        #expect(own.contains(LogCoverageTests.Written(.info, "columnRemoved index=2")))
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("Waist") }, "never a title")
    }

    @Test("Where columns can be removed, the sideways columns are a group VoiceOver reads before the rows")
    func removableColumnsAreReached() {
        #expect(DataTableLook.columnsAccessibility(removesColumns: false).isHidden, "read through the rows, as before")
        #expect(DataTableLook.partsAccessibility(removesColumns: false) == ViewAccessibility())
        let columns = DataTableLook.columnsAccessibility(removesColumns: true)
        #expect(!columns.isHidden)
        #expect(columns.element == .container, "its remove buttons stay buttons of their own")
        let row = DataTableLook.rowAccessibility(
            Self.rows[0],
            columns: Self.columns,
            highlightedColumn: nil,
            isHighlighted: false,
            isTappable: false
        )
        #expect(columns.sortPriority > row.sortPriority, "the titles' row first, as stacked heads come before the rows")
        #expect(DataTableLook.partsAccessibility(removesColumns: true).isHidden, "each cell and title is still skipped")
    }

    /// What the drawing applies is a flat list, a value under a hidden view included, so the group is found by its own
    /// value: drawn hidden, as a table whose columns can't be removed draws them, it isn't there.
    @Test("Drawn, a removable table's sideways columns are that group, read before every row, never hidden as a whole")
    func removableColumnsDrawn() {
        func applied(removable: Bool) -> [ViewAccessibility] {
            let table = DataTable(columns: Self.columns, rows: Self.rows, onColumnRemove: removable ? { _ in } : nil)
            return AppliedAccessibilityReading.values(in: table.frame(width: 320))
        }
        let group = DataTableLook.columnsAccessibility(removesColumns: true)
        let removable = applied(removable: true)
        #expect(removable.contains(group), "the remove buttons sit in a group VoiceOver enters")
        let rows = removable.filter { $0.element == .ignoringParts }
        #expect(rows.count == Self.rows.count)
        #expect(rows.allSatisfy { $0.sortPriority < group.sortPriority }, "the remove buttons before the rows")
        #expect(!applied(removable: false).contains(group), "without removal the columns are read through the rows")
    }

    @Test("Stacked, the table starts with its columns' heads only where they have a picture or can be removed")
    func stackedHeadsShown() {
        #expect(!DataTableLook.showsHeads(columns: Self.columns, removesColumns: false))
        #expect(DataTableLook.showsHeads(columns: Self.columns, removesColumns: true))
        #expect(DataTableLook.showsHeads(columns: Self.picturedColumns, removesColumns: false))
        let firstPictured = [Self.picturedColumns[0]] + Self.columns.dropFirst()
        #expect(!DataTableLook.showsHeads(columns: firstPictured, removesColumns: false), "the rows' names carry none")
    }

    @Test("Stacked, a removable table still offers each column's remove button, and it still removes")
    func stackedRemoval() throws {
        let removed = HeldValue<[Int]>([])
        let table = DataTable(columns: Self.columns, rows: Self.rows, onColumnRemove: { removed.value.append($0) })
            .frame(width: 320)
            .environment(\.dynamicTypeSize, .accessibility3)
        let drawn = DrawnAccessibility(table)
        let labels = drawn.applied.compactMap { AccessibilityWords($0).label }
        #expect(labels.contains("Remove Chest"))
        #expect(labels.contains("Remove Waist"))
        try drawn.activate(named: "Remove Chest")
        #expect(removed.value == [1])
        for row in Self.rows {
            let reading = DataTableLook.rowAccessibility(
                row,
                columns: Self.columns,
                highlightedColumn: nil,
                isHighlighted: false,
                isTappable: false
            )
            #expect(drawn.applied.contains(reading), "the rows read as they do without heads")
        }
    }

    @Test(
        "Stacked, the columns' heads come before the rows; without pictures or removal the rows start the table",
        arguments: [false, true]
    )
    func stackedHeadsFirst(removable: Bool) throws {
        let columns = [
            DataTable.Column(id: "A", title: Text(verbatim: "A")),
            DataTable.Column(id: "B", title: ComponentDirection.probe(ComponentDirection.red))
        ]
        let row = DataTable.Row(
            id: "probe",
            header: ComponentDirection.probe(ComponentDirection.blue),
            cells: [Text(verbatim: "1")]
        )
        let table = DataTable(columns: columns, rows: [row], onColumnRemove: removable ? { _ in } : nil)
            .frame(width: 320)
            .environment(\.dynamicTypeSize, .accessibility3)
        let pixels = try ComponentDirection.draw(table, in: .solid, direction: .leftToRight)
        let title = try Self.rows(of: ComponentDirection.red, in: pixels)
        let name = try Self.rows(of: ComponentDirection.blue, in: pixels)
        if removable {
            #expect(title.lowerBound < name.lowerBound, "the head's title is over the row: \(title), \(name)")
        } else {
            #expect(title.lowerBound > name.lowerBound, "the title shows only in the row, after its name")
        }
    }

    @Test(
        "A removable table's columns follow its rows' names, left to right and right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func removableRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let row = DataTable.Row(
            id: "probe",
            header: ComponentDirection.probe(ComponentDirection.red),
            cells: [ComponentDirection.probe(ComponentDirection.blue)]
        )
        let table = DataTable(columns: Self.probeColumns, rows: [row], onColumnRemove: { _ in }).frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: table,
            family: family,
            direction: direction
        )
    }

    @Test("With pictures and removal, it stays inside a narrow phone at the default size and the largest",
          arguments: ScriptRenderingTests.textSizes)
    func picturedInside(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            DataTable(columns: Self.picturedColumns, rows: Self.rows, onColumnRemove: { _ in }),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("A column removed is written at info, by its index")
    func removalLog() {
        let log = ComponentLog()
        let events = DataTableEvents(log: log.log)
        var removed: [Int] = []
        DataTableLook.removeColumn(1, events: events) { removed.append($0) }
        #expect(removed == [1])
        #expect(log.written == [LogCoverageTests.Written(.info, "columnRemoved index=1")])
    }
}
