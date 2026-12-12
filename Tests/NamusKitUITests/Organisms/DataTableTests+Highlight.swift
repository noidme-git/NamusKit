import SwiftUI
import Testing
@testable import NamusKitUI

/// A data table's highlighted rows and columns: what VoiceOver hears of a highlighted column, and the surface the
/// theme draws a highlight on.
extension DataTableTests {
    @Test("A highlighted column's cell, or a row's name in the first column, reads as highlighted; an empty one isn't")
    func highlightedColumnWords() {
        func words(_ row: DataTable.Row, highlightedColumn: Int) -> AccessibilityWords {
            AccessibilityWords(DataTableLook.rowAccessibility(
                row,
                columns: Self.columns,
                highlightedColumn: highlightedColumn,
                isHighlighted: false,
                isTappable: false
            ))
        }
        let waist = words(Self.rows[0], highlightedColumn: 2)
        #expect(waist.label == "Size: S")
        #expect(waist.value == "Chest: 91 cm, Waist: 76 cm, highlighted")
        let chest = words(Self.rows[0], highlightedColumn: 1)
        #expect(chest.value == "Chest: 91 cm, highlighted, Waist: 76 cm")
        let names = words(Self.rows[0], highlightedColumn: 0)
        #expect(names.label == "Size: S, highlighted")
        #expect(names.value == "Chest: 91 cm, Waist: 76 cm")
        #expect(words(Self.rows[1], highlightedColumn: 2).value == "Chest: 96 cm", "an empty cell isn't read at all")
        let drawn = DataTable(columns: Self.columns, rows: Self.rows, highlightedColumn: 2)
        let applied = AppliedAccessibilityReading.values(in: drawn.frame(width: 320))
        let reading = DataTableLook.rowAccessibility(
            Self.rows[0],
            columns: Self.columns,
            highlightedColumn: 2,
            isHighlighted: false,
            isTappable: false
        )
        #expect(applied.contains(reading), "the drawn row reads its highlighted cell so")
    }

    @Test("Its highlight is the theme's selected surface: its tone's quiet colour, edged where selection is outlined")
    func highlightRequest() {
        let request = DataTableLook.highlight(tone: .success)
        #expect(request.isSelected)
        #expect(request.tone == .success)
        for family in Theme.Family.allCases {
            let theme = family.theme
            let palette = theme.palette(for: .light)
            let look = SurfaceLook(request, in: theme, appearance: .light)
            #expect(look.fill == .color(palette[.success].surface), "\(family)")
            #expect(look.elevation == 0, "\(family): no shadow over the next cell")
            let edge = look.edge.map(\.color)
            #expect(edge == (theme.borders.outlinesSelection ? palette[.success].text : nil), "\(family)")
        }
    }

    @Test(
        "A highlighted row draws its tone's quiet colour, and its edge in the families that outline selection",
        arguments: Theme.Family.allCases
    )
    func highlightDrawn(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let row = DataTable.Row(
            id: "probe",
            header: ComponentDirection.probe(ComponentDirection.red),
            cells: [ComponentDirection.probe(ComponentDirection.blue)]
        )
        func drawn(highlightedRow: Int?) throws -> Pixels {
            let table = DataTable(
                columns: [Text(verbatim: "A"), Text(verbatim: "B")],
                rows: [row],
                highlightedRow: highlightedRow
            )
            .frame(width: 300)
            return try ComponentDirection.draw(table, in: family, direction: .leftToRight)
        }
        let highlighted = try drawn(highlightedRow: 0)
        let plain = try drawn(highlightedRow: nil)
        let fill = palette[.accent].surface
        let edge = palette[.accent].text
        #expect(highlighted.centreColumn(of: fill) != nil, "the highlight shows")
        #expect(plain.centreColumn(of: fill) == nil)
        let outlines = family.theme.borders.outlinesSelection
        #expect((highlighted.centreColumn(of: edge) != nil) == outlines, "edged where the family outlines selection")
        #expect(plain.centreColumn(of: edge) == nil)
    }
}
