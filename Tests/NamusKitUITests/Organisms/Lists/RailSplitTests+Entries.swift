import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A rail split's entries as they're drawn, in the rail and as chips at accessibility sizes, and the placeholders that
/// stand for a loading pane.
extension RailSplitTests {
    /// A split of three aisles choosing into `selection`, at `textSize`, writing to `log`.
    static func choosing(_ selection: HeldValue<String>, textSize: DynamicTypeSize, log: ComponentLog) -> some View {
        RailSplit(items: aisles(3), selection: selection.binding) { aisle in
            Text(verbatim: aisle.id)
        } pane: { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .frame(width: 360, height: 400)
        .environment(\.dynamicTypeSize, textSize)
        .log(log.log)
    }

    /// Choosing was tested only through the rule it calls.
    @Test("Activating an entry in the rail, as VoiceOver and Voice Control do, chooses it and writes its place")
    func activatingChooses() throws {
        let log = ComponentLog()
        let selection = HeldValue("aisle-0")
        let drawn = DrawnAccessibility(Self.choosing(selection, textSize: .large, log: log))
        try drawn.activate { $0 == RailSplitLook.entryAccessibility(index: 2, count: 3, isChosen: false) }
        #expect(selection.value == "aisle-2")
        let own = log.sink.entries.filter { $0.category == RailSplitEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "chosen index=2")])
    }

    /// At accessibility sizes the split drew a chip row of its own beside the kit's tab strip, which draws a row of
    /// tabs that always keeps one chosen: two owners of one row. Before that, each chip was a toggle that could be
    /// turned off, which did nothing but write a chip's tap. Then the strip wrote a chip's choice under its own
    /// category, so one split's choice changed category with the text size, and read as a tabbed screen's.
    @Test("At accessibility sizes the chips are a tab strip: activating one chooses it, written as the split's choice")
    func chipsAreATabStrip() throws {
        let log = ComponentLog()
        let selection = HeldValue("aisle-0")
        let drawn = DrawnAccessibility(Self.choosing(selection, textSize: .accessibility3, log: log))
        let chosen = TabStripLook.tabAccessibility(title: nil, count: nil, index: 0, of: 3, isChosen: true)
        #expect(drawn.applied.contains(chosen), "the chosen chip reads as the strip's chosen tab, by the app's words")
        try drawn.activate { $0.value?.spokenEnglish == "3 of 3" && $0.traits.contains(.isButton) }
        #expect(selection.value == "aisle-2")
        let own = log.sink.entries.filter { $0.category == RailSplitEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "chosen index=2")], "the entry a choice in the rail writes")
        #expect(log.sink.entries.allSatisfy { $0.category != TabStripEvents.category }, "written once, as the split's")
        #expect(log.sink.entries.allSatisfy { $0.category != ChipToggle.category }, "no chip's tap")
        #expect(!drawn.applied.contains(ChipToggle.accessibility(isOn: true)))
        #expect(!drawn.applied.contains(ChipToggle.accessibility(isOn: false)))
    }

    /// The square in a placeholder row was 48 points in every theme and at every text size, so at large sizes it sat
    /// small beside lines that grew, and stood for none of the rows it was drawn for.
    @Test("A placeholder row's picture is a list row's: it follows the density and grows with the text, to its limit")
    func placeholderSide() {
        #expect(RailSplitLook.placeholderSide(density: .regular, textScale: 1) == 40)
        #expect(RailSplitLook.placeholderSide(density: .compact, textScale: 1) < 40)
        #expect(RailSplitLook.placeholderSide(density: .comfortable, textScale: 1) > 40)
        #expect(RailSplitLook.placeholderSide(density: .regular, textScale: 1.3) > 40)
        #expect(RailSplitLook.placeholderSide(density: .regular, textScale: 3) == 60, "half as large again at most")
    }

    /// Drawn, the placeholders took the same square in every theme. A render on the Mac doesn't scale text metrics
    /// with the text size, so the growth is checked on the rule above, and the drawing on the density.
    @Test("A loading pane's pictures are drawn at the theme's density")
    func placeholderPictures() throws {
        func pictureRows(density: Theme.Density) throws -> Int {
            var theme = Theme.Family.solid.theme
            theme.density = density
            let pixels = try ComponentDirection.draw(
                RailSplitPlaceholders()
                    .frame(width: 240)
                    .theme(theme),
                in: .solid,
                direction: .leftToRight
            )
            // Down a column just inside the leading edge: the heading's line, then the first row's picture.
            let column = (8 + 2) * 2
            let inked = (0..<pixels.height).filter { pixels.colour(column: column, row: $0).alpha > 0 }
            let runs = inked.reduce(into: [[Int]]()) { runs, row in
                if let last = runs.last?.last, last == row - 1 {
                    runs[runs.count - 1].append(row)
                } else {
                    runs.append([row])
                }
            }
            return try #require(runs.dropFirst().first, "a picture under the heading's line").count
        }
        let compact = try pictureRows(density: .compact)
        let regular = try pictureRows(density: .regular)
        let comfortable = try pictureRows(density: .comfortable)
        #expect(compact < regular && regular < comfortable, "\(compact), \(regular) and \(comfortable) rows")
    }
}
