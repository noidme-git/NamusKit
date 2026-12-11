import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A section header, expandable text and a fact row: what they read, write and draw.
@MainActor
struct ContentMoleculeTests {
    // MARK: - Section header

    @Test("A section header's title and count are one heading, and its action a button named by its words")
    func sectionHeaderWords() {
        #expect(SectionHeaderLook.titleAccessibility.element == .combined)
        #expect(SectionHeaderLook.titleAccessibility.traits == .isHeader)
        let header = SectionHeader(String("Similar items"), count: 24, actionTitle: Text(verbatim: "See all")) {}
        let applied = AppliedAccessibilityReading.values(in: header)
        #expect(applied.contains(SectionHeaderLook.titleAccessibility))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        let plain = AppliedAccessibilityReading.values(in: SectionHeader(String("Recent")))
        #expect(!plain.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("A tap on a section header's action writes it, then runs the action")
    func sectionHeaderAction() {
        let sink = InMemoryLogSink()
        let events = SectionHeaderEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        var entriesWhenRun = -1
        SectionHeader.perform({ entriesWhenRun = sink.entries.count }, events: events)
        #expect(entriesWhenRun == 1)
        #expect(sink.entries.map(\.message) == ["actionTapped"])
    }

    // MARK: - Expandable text

    @Test("The button shows only while the words are cut, or while they show whole")
    func expandableButton() {
        #expect(!ExpandableTextHeights(shown: 60, whole: 60.5).showsButton(isExpanded: false))
        #expect(ExpandableTextHeights(shown: 60, whole: 120).showsButton(isExpanded: false))
        #expect(ExpandableTextHeights(shown: 120, whole: 120).showsButton(isExpanded: true))
    }

    @Test("The button reads \"Read more\" while the words are cut and \"Read less\" while they show whole")
    func expandableWords() {
        #expect(ViewAccessibility.Words.kit(ExpandableTextLook.buttonTitle(isExpanded: false)).english == "Read more")
        #expect(ViewAccessibility.Words.kit(ExpandableTextLook.buttonTitle(isExpanded: true)).english == "Read less")
        let shown = AppliedAccessibilityReading.values(in: ExpandableText("Words", isExpanded: .constant(true)))
        #expect(shown.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("Showing the words whole and cutting them again turns the binding over and writes each")
    func expandableToggle() {
        let sink = InMemoryLogSink()
        let events = ExpandableTextEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let isExpanded = HeldValue(false)
        ExpandableText.toggle(isExpanded.binding, motion: .calm, events: events)
        #expect(isExpanded.value)
        ExpandableText.toggle(isExpanded.binding, motion: .calm, events: events)
        #expect(!isExpanded.value)
        #expect(sink.entries.map(\.message) == ["expanded", "collapsed"])
    }

    // MARK: - Fact row

    @Test("A fact row's label is quieter than its value, and a total's both stand out")
    func factRoles() {
        #expect(FactRowTokens().roles(isEmphasized: false) == (label: .secondary, value: .body))
        #expect(FactRowTokens().roles(isEmphasized: true) == (label: .emphasis, value: .emphasis))
        let price = FactRowTokens(emphasizedTextRole: .price).roles(isEmphasized: true)
        #expect(price == (label: .price, value: .price))
    }

    @Test("A fact row is one element; a concealed value reads \"Hidden\", never what stands in for it")
    func factWords() {
        let shown = FactRow(Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: "5′ 8″"))))
        #expect(AppliedAccessibilityReading.values(in: shown).contains(FactRowLook.accessibility))
        let concealed = FactRow(Fact(id: "income", label: Text(verbatim: "Income"), value: .concealed))
        let applied = AppliedAccessibilityReading.values(in: concealed)
        let cover = ConcealedLook.coverAccessibility(label: Text(FactRowLook.hidden))
        #expect(applied.contains { $0 == cover && AccessibilityWords($0).label == "Hidden" })
        #expect(applied.contains(ConcealedLook.contentAccessibility(isConcealed: true)))
    }

    @Test("A fact's value hidden and then shown writes that change, never its label or value")
    func factConcealment() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let words = LogCoverageTests.appText
        func row(_ value: Fact.Value) -> some View {
            FactRow(Fact(id: words, label: Text(verbatim: words), value: value)).log(log)
        }
        let stage = Stage(row(.concealed))
        stage.show(row(.shown(Text(verbatim: words))))
        #expect(sink.entries.map(\.message) == ["concealment from=concealed to=shown"])
        #expect(sink.entries.map(\.category) == [ConcealedEvents.category])
    }
}
