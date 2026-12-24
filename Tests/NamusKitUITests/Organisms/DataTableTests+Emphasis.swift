import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A row the app sets apart, such as an attribute whose values differ in a comparison: its cells in the emphasis text
/// role, on no surface, and the app's words read after its name, never shown.
extension DataTableTests {
    /// The size chart's first row, set apart in `words`.
    static func setApart(_ words: Text?) -> DataTable.Row {
        DataTable.Row(id: "s", header: Text(verbatim: "S"), cells: Self.rows[0].cells, emphasis: words)
    }

    @Test("A row is like the rest unless the app gives words that set it apart, and keeps the words it's given")
    func emphasisGiven() {
        #expect(Self.rows.allSatisfy { $0.emphasis == nil })
        #expect(Self.setApart(Text(verbatim: "Differs")).emphasis == Text(verbatim: "Differs"))
    }

    @Test("VoiceOver reads a set-apart row's words after its name, its cells as before, and doesn't call it selected")
    func emphasisWords() {
        let row = Self.setApart(Text(verbatim: "Differs"))
        func reading(isTappable: Bool) -> ViewAccessibility {
            DataTableLook.rowAccessibility(
                row,
                columns: Self.columns,
                highlightedColumn: nil,
                isHighlighted: false,
                isTappable: isTappable
            )
        }
        let words = AccessibilityWords(reading(isTappable: true))
        #expect(words.label == "Size: S, Differs")
        #expect(words.value == "Chest: 91 cm, Waist: 76 cm")
        #expect(words.inputLabels == ["S"], "Voice Control still answers to the row's name alone")
        #expect(!reading(isTappable: true).traits.contains(.isSelected), "setting a row apart isn't highlighting it")
        let applied = AppliedAccessibilityReading.values(
            in: DataTable(columns: Self.columns, rows: [row, Self.rows[1]]).frame(width: 320)
        )
        #expect(applied.contains(reading(isTappable: false)), "the drawn row reads so")
        let plain = DataTableLook.rowAccessibility(
            Self.rows[1],
            columns: Self.columns,
            highlightedColumn: nil,
            isHighlighted: false,
            isTappable: false
        )
        #expect(applied.contains(plain), "a row the app doesn't set apart reads as before")
        #expect(AccessibilityWords(plain).label == "Size: M")
    }

    @Test(
        "A set-apart row draws its cells heavier, in the grid and stacked, on no surface, and never shows its words",
        arguments: Theme.Family.allCases, [DynamicTypeSize.large, .accessibility3]
    )
    func emphasisDrawn(family: Theme.Family, textSize: DynamicTypeSize) throws {
        func drawn(emphasis: Text?) throws -> Pixels {
            let row = DataTable.Row(
                id: "probe",
                header: Text(verbatim: "A"),
                cells: [Text(verbatim: "mmmm").foregroundStyle(Color(ComponentDirection.blue))],
                emphasis: emphasis
            )
            let table = DataTable(columns: Self.probeColumns, rows: [row])
                .frame(width: 300)
                .environment(\.dynamicTypeSize, textSize)
            return try ComponentDirection.draw(table, in: family, direction: .leftToRight)
        }
        func ink(_ pixels: Pixels) -> Int {
            pixels.count(of: ComponentDirection.blue, inColumns: 0..<pixels.width)
        }
        let plain = try drawn(emphasis: nil)
        let apart = try drawn(emphasis: ComponentDirection.probe(ComponentDirection.red))
        #expect(ink(apart) > ink(plain), "heavier: \(ink(apart)) blue pixels against \(ink(plain))")
        #expect(apart.centreColumn(of: ComponentDirection.red) == nil, "the words are VoiceOver's alone")
        let palette = family.theme.palette(for: .light)
        let highlight = palette[DataTableTokens().resolvedHighlightTone].surface
        #expect(apart.centreColumn(of: highlight) == nil, "no surface: that's the highlighted row's and column's")
        #expect(plain.centreColumn(of: highlight) == nil)
    }
}
