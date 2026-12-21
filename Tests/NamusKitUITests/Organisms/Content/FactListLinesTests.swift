import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A fact list of lines, words alone after a bullet, such as a product's highlights: collapsed as facts collapse, and
/// read one line at a time.
@MainActor
struct FactListLinesTests {
    static func lines(_ count: Int) -> [Text] {
        (0..<count).map { Text(verbatim: "Line \($0)") }
    }

    @Test("Collapsed, it shows the first lines and offers Show all; whole, it shows them all and offers nothing")
    func collapsed() {
        let collapsed = AppliedAccessibilityReading.values(
            in: FactList(String("Highlights"), lines: Self.lines(3), collapsedCount: 2)
        )
        #expect(collapsed.filter { $0 == FactListLook.lineAccessibility }.count == 2)
        #expect(collapsed.contains(ButtonChromeLook.labelAccessibility), "the header's Show all button")
        let whole = AppliedAccessibilityReading.values(in: FactList(String("Highlights"), lines: Self.lines(3)))
        #expect(whole.filter { $0 == FactListLook.lineAccessibility }.count == 3)
        #expect(!whole.contains(ButtonChromeLook.labelAccessibility), "nothing to show")
        let none = AppliedAccessibilityReading.values(
            in: FactList(String("Highlights"), lines: Self.lines(3), collapsedCount: -1)
        )
        #expect(!none.contains(FactListLook.lineAccessibility), "none shown, not fewer")
        #expect(none.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("Each line is one element, its bullet hidden from VoiceOver")
    func reading() {
        #expect(FactListLook.lineAccessibility.element == .combined)
        let hidden = { (count: Int) in
            AppliedAccessibilityReading.values(in: FactList(String("Highlights"), lines: Self.lines(count)))
                .filter { $0 == .hidden }
                .count
        }
        #expect(hidden(2) - hidden(0) == 2, "each line's bullet")
    }

    @Test("Once Show all reveals the rest, VoiceOver moves to the first line it revealed, as the button goes")
    func focusAfterShowingAll() {
        let rows = FactListRow.lines(Self.lines(8))
        #expect(FactListLook.firstRevealed(rows, collapsedCount: 6) == .line(6))
        #expect(FactListLook.firstRevealed(rows, collapsedCount: 0) == .line(0))
        #expect(FactListLook.firstRevealed(rows, collapsedCount: -1) == .line(0), "none shown, so the first")
        #expect(FactListLook.firstRevealed(rows, collapsedCount: 8) == nil, "none was hidden")
        #expect(FactListLook.firstRevealed(rows, collapsedCount: nil) == nil)
        // Facts keep their own identifiers.
        let facts = FactListRow.facts(FactListTests.facts(3))
        #expect(FactListLook.firstRevealed(facts, collapsedCount: 1) == .fact("fact1"))
    }

    @Test("Drawing lines and showing them all writes what a list of facts writes, and never a line")
    func log() {
        let log = ComponentLog()
        let list = FactList(String("Highlights"), lines: [Text(verbatim: "line-words")], collapsedCount: 0)
        _ = Stage(list.log(log.log))
        #expect(!log.sink.entries.contains { $0.category == FactListEvents.category }, "drawing writes nothing")
        let isShowingAll = HeldValue(false)
        FactListLook.showAll(
            isShowingAll.binding,
            revealing: 1,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: FactListEvents(log: log.log)
        )
        #expect(log.written == [
            LogCoverageTests.Written(.info, "showAll"),
            LogCoverageTests.Written(.debug, "revealed count=1")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("line-words") })
    }

    @Test(
        "Each line's bullet comes before its words, from the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let list = FactList(
            Text(verbatim: "Highlights"),
            lines: [ComponentDirection.probe(ComponentDirection.red), ComponentDirection.probe(ComponentDirection.blue)]
        )
        .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: list,
            family: family,
            direction: direction
        )
        // The bullet's room before the words: the line's words start further in than the title.
        let titled = FactList(ComponentDirection.probe(ComponentDirection.blue), lines: [
            ComponentDirection.probe(ComponentDirection.red)
        ])
        .frame(width: 280)
        let pixels = try ComponentDirection.draw(titled, in: family, direction: direction)
        let title = Self.columns(showing: ComponentDirection.blue, in: pixels)
        let line = Self.columns(showing: ComponentDirection.red, in: pixels)
        let isLeftToRight = direction == .leftToRight
        let lineStart = try #require(isLeftToRight ? line.first : line.last, "the line draws")
        let titleStart = try #require(isLeftToRight ? title.first : title.last, "the title draws")
        let isIndented = isLeftToRight ? lineStart > titleStart : lineStart < titleStart
        #expect(isIndented, "\(family), \(direction): the bullet before the words")
    }

    /// The columns, left first, with a pixel that shows `colour`.
    static func columns(showing colour: SRGBColor, in pixels: Pixels) -> [Int] {
        (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.shows(colour, column: column, row: row) }
        }
    }

    @Test(
        "A line in each script shows whole, wrapping at the largest sizes, inside the list",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { line in
            FactList(Text(verbatim: "Highlights"), lines: [line])
        }
    }
}
