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
        let header = SectionHeader(String("Similar items"), count: 24, actionTitle: String("See all")) {}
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

    /// `view` drawn in `family`, light, in `direction`, and the middle column, from 0 to 1 across it, of its pixels in
    /// `colour`.
    static func centre(
        of colour: SRGBColor,
        in view: some View,
        family: Theme.Family,
        direction: LayoutDirection
    ) throws -> Double? {
        let drawn = view
            .theme(family.theme)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, direction)
        let pixels = try #require(OffscreenDrawing.image(of: drawn).flatMap(Pixels.init))
        return pixels.centreColumn(of: colour).map { $0 / Double(pixels.width) }
    }

    @Test(
        "A section header's action is at the trailing edge: the right, or the left right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func sectionHeaderMirrors(family: Theme.Family) throws {
        let action = family.theme.palette(for: .light).accent.text
        let header = SectionHeader(String("Recent"), actionTitle: String("See all")) {}.frame(width: 300)
        let leftToRight = try #require(try Self.centre(of: action, in: header, family: family, direction: .leftToRight))
        let rightToLeft = try #require(try Self.centre(of: action, in: header, family: family, direction: .rightToLeft))
        #expect(leftToRight > 0.6, "\(family)")
        #expect(rightToLeft < 0.4, "\(family)")
    }

    /// The action drew its own words in the accent, so `.disabled(true)` left "See all" looking tappable.
    @Test("A disabled section header's action turns to the secondary text colour")
    func sectionHeaderDisabled() throws {
        let palette = Theme.solid.palette(for: .light)
        func pixels(isEnabled: Bool) throws -> Pixels {
            let header = SectionHeader(String("Recent"), actionTitle: String("See all")) {}
                .frame(width: 300)
                .disabled(!isEnabled)
                .theme(.solid)
                .environment(\.colorScheme, .light)
            return try #require(OffscreenDrawing.image(of: header).flatMap(Pixels.init))
        }
        let enabled = try pixels(isEnabled: true)
        #expect(enabled.count(of: palette.accent.text, inColumns: 0..<enabled.width) > 0)
        let disabled = try pixels(isEnabled: false)
        #expect(disabled.count(of: palette.accent.text, inColumns: 0..<disabled.width) == 0)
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
        let cover = ConcealedLook.coverAccessibility(label: Text(ConcealedLook.hidden))
        #expect(applied.contains { $0 == cover && AccessibilityWords($0).label == "Hidden" })
        #expect(applied.contains(ConcealedLook.contentAccessibility(isConcealed: true)))
    }

    @Test(
        "A fact row's value is at the trailing edge and its label at the leading one, in both directions",
        arguments: Theme.Family.allCases
    )
    func factMirrors(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        // The label is in the secondary text colour and the value in the primary one.
        let row = FactRow(Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: "175"))))
            .frame(width: 300)
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let value = try #require(
                try Self.centre(of: palette.primaryText, in: row, family: family, direction: direction)
            )
            let label = try #require(
                try Self.centre(of: palette.secondaryText, in: row, family: family, direction: direction)
            )
            if direction == .leftToRight {
                #expect(value > 0.6 && label < 0.4, "\(family)")
            } else {
                #expect(value < 0.4 && label > 0.6, "\(family)")
            }
        }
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
