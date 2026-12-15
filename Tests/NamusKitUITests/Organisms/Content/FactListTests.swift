import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FactListTests {
    static func facts(_ count: Int, concealing concealed: Set<Int> = []) -> [Fact] {
        (0..<count).map { index in
            Fact(
                id: "fact\(index)",
                label: Text(verbatim: "Label \(index)"),
                value: concealed.contains(index) ? .concealed : .shown(Text(verbatim: "Value \(index)"))
            )
        }
    }

    @Test("Collapsed, it shows the first facts and counts the rest; without a count, or with room, it shows them all")
    func collapsed() {
        let facts = Self.facts(8)
        let shown = FactListLook.shown(facts, collapsedCount: 6, isShowingAll: false)
        #expect(shown.map(\.id) == facts.prefix(6).map(\.id))
        #expect(FactListLook.hiddenCount(facts, collapsedCount: 6, isShowingAll: false) == 2)
        #expect(FactListLook.shown(facts, collapsedCount: 6, isShowingAll: true).count == 8)
        #expect(FactListLook.hiddenCount(facts, collapsedCount: 6, isShowingAll: true) == 0)
        #expect(FactListLook.hiddenCount(facts, collapsedCount: nil, isShowingAll: false) == 0)
        #expect(FactListLook.hiddenCount(facts, collapsedCount: 10, isShowingAll: false) == 0)
        #expect(FactListLook.hiddenCount(facts, collapsedCount: -1, isShowingAll: false) == 8, "none shown, not fewer")
    }

    @Test("Show all reveals the rest, written at info, with how many it revealed at debug; never a fact")
    func showAll() {
        let log = ComponentLog()
        let isShowingAll = HeldValue(false)
        FactListLook.showAll(
            isShowingAll.binding,
            revealing: 2,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: FactListEvents(log: log.log)
        )
        #expect(isShowingAll.value)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "showAll"),
            LogCoverageTests.Written(.debug, "revealed count=2")
        ])
    }

    @Test("Once Show all reveals the rest, VoiceOver moves to the first fact it revealed, as the button goes")
    func focusAfterShowingAll() {
        let facts = Self.facts(8)
        #expect(FactListLook.firstRevealed(facts, collapsedCount: 6) == "fact6")
        #expect(FactListLook.firstRevealed(facts, collapsedCount: 0) == "fact0")
        #expect(FactListLook.firstRevealed(facts, collapsedCount: -1) == "fact0", "none shown, so the first")
        #expect(FactListLook.firstRevealed(facts, collapsedCount: 8) == nil, "none was hidden")
        #expect(FactListLook.firstRevealed(facts, collapsedCount: nil) == nil)
    }

    @Test("Collapsed, the header offers Show all; shown whole, it offers nothing; each fact reads as its row reads")
    func words() {
        #expect(String(localized: FactListLook.showAllWords) == "Show all")
        let collapsed = AppliedAccessibilityReading.values(
            in: FactList(String("Specifications"), facts: Self.facts(3, concealing: [1]), collapsedCount: 2)
        )
        #expect(collapsed.filter { $0 == FactRowLook.accessibility }.count == 2)
        #expect(collapsed.contains(ButtonChromeLook.labelAccessibility), "the header's Show all button")
        let whole = AppliedAccessibilityReading.values(
            in: FactList(String("Specifications"), facts: Self.facts(3))
        )
        #expect(whole.filter { $0 == FactRowLook.accessibility }.count == 3)
        #expect(!whole.contains(ButtonChromeLook.labelAccessibility), "nothing to show")
    }

    @Test(
        "Its title and each label start at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let list = FactList(ComponentDirection.probe(ComponentDirection.red), facts: [])
            .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: list,
            family: family,
            direction: direction
        )
        let facts = [Fact(id: "one", label: ComponentDirection.probe(ComponentDirection.blue), value: .concealed)]
        let labelled = FactList(Text(verbatim: "Specs"), facts: facts)
            .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.blue,
            isLeading: true,
            in: labelled,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A title and a fact in each script show whole, wrapping at the largest sizes, inside the list",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            FactList(title, facts: Self.facts(1))
        }
        // A short value, as FactRow's own test draws it: how a row splits its width between a label and a longer
        // value is FactRow's.
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            FactList(
                Text(verbatim: "Specs"),
                facts: [Fact(id: "one", label: label, value: .shown(Text(verbatim: sample.label)))]
            )
        }
    }

    @Test(
        "A fact whose value is as long as its label shows whole in each script, a FactRow limit at the default size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scriptsLongValue(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try withKnownIssue("""
            FactRow's limit: at its ideal width, its side-by-side layout offers the value half the width, and a \
            value as long as the label wraps inside the row's one-line frame
            """) {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
                FactList(Text(verbatim: "Specs"), facts: [Fact(id: "one", label: label, value: .shown(label))])
            }
        } when: {
            textSize == .large
        }
    }

    @Test("The space around its rows and between them comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = FactListMetrics(FactListTokens(), in: theme)
        #expect(standard.padding == theme.spacing.medium)
        #expect(standard.rowSpacing == theme.spacing.small)
        let custom = FactListMetrics(FactListTokens(padding: 6, rowSpacing: 3), in: theme)
        #expect(custom.padding == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.rowSpacing == TokenSafety.length((3 * theme.density.scale).rounded()))
    }
}
