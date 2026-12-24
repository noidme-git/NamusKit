import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A section header and expandable text: what they read, write and draw.
@MainActor
struct ContentMoleculeTests {
    // MARK: - Section header

    @Test("A section header's title and count are one heading, and its action a button named by its words")
    func sectionHeaderWords() {
        #expect(SectionHeaderLook.titleAccessibility.element == .combined)
        #expect(SectionHeaderLook.titleAccessibility.traits == .isHeader)
        let header = SectionHeader(String("Similar items"), count: 24, actionTitle: String("See All")) {}
        let applied = AppliedAccessibilityReading.values(in: header)
        #expect(applied.contains(SectionHeaderLook.titleAccessibility))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        let plain = AppliedAccessibilityReading.values(in: SectionHeader(String("Recent")))
        #expect(!plain.contains(ButtonChromeLook.labelAccessibility))
    }

    /// The action had no activation in the kit's reading, so a drawn test of a view built on the header, such as a
    /// strip's See All, couldn't activate it as VoiceOver, Voice Control and Full Keyboard Access do.
    @Test("Activating a section header's drawn action writes it, then runs the action, as a tap does")
    func sectionHeaderActivation() throws {
        let log = ComponentLog()
        let runs = HeldValue(0)
        let drawn = DrawnAccessibility(
            SectionHeader(String("Similar items"), count: 24, actionTitle: String("See All")) {
                runs.value += 1
            }
            .log(log.log)
        )
        try drawn.activate()
        #expect(runs.value == 1)
        #expect(log.written == [Written(.info, "actionTapped")])
        #expect(throws: DrawnAccessibility.Missing.self) {
            try DrawnAccessibility(SectionHeader(String("Recent"))).activate()
        }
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

    @Test(
        "A section header's action is at the trailing edge: the right, or the left right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func sectionHeaderMirrors(family: Theme.Family) throws {
        let action = family.theme.palette(for: .light).accent.text
        let header = SectionHeader(String("Recent"), actionTitle: String("See All")) {}.frame(width: 300)
        let leftToRight = try #require(
            try ComponentDirection.centre(of: action, in: header, family: family, direction: .leftToRight)
        )
        let rightToLeft = try #require(
            try ComponentDirection.centre(of: action, in: header, family: family, direction: .rightToLeft)
        )
        #expect(leftToRight > 0.6, "\(family)")
        #expect(rightToLeft < 0.4, "\(family)")
    }

    /// The action drew its own words in the accent, so `.disabled(true)` left "See All" looking tappable.
    @Test("A disabled section header's action turns to the secondary text colour")
    func sectionHeaderDisabled() throws {
        let palette = Theme.solid.palette(for: .light)
        func pixels(isEnabled: Bool) throws -> Pixels {
            let header = SectionHeader(String("Recent"), actionTitle: String("See All")) {}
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

    @Test("The button shows only where cutting the words to their lines hides more than a rounding")
    func expandableButton() {
        #expect(!ExpandableTextHeights(collapsed: 60, whole: 60.5).showsButton)
        #expect(ExpandableTextHeights(collapsed: 60, whole: 120).showsButton)
        #expect(!ExpandableTextHeights(collapsed: 120, whole: 120).showsButton, "words that fit, however they show")
    }

    /// While an app showed words that fit whole, a "Read Less" showed that cut nothing.
    @Test("As drawn, the button shows only where the cut words hide some, whether they show cut or whole")
    func expandableButtonDrawn() async {
        func showsButton(_ words: String, isExpanded: Bool) async -> Bool {
            let drawn = DrawnAccessibility(ExpandableText(words, isExpanded: .constant(isExpanded)).frame(width: 260))
            await settle()
            drawn.draw()
            return drawn.applied.contains(ButtonChromeLook.labelAccessibility)
        }
        let short = "Fits on one line."
        let long = String(repeating: "Soft cotton, cut for an easy fit, with a pocket at the chest. ", count: 6)
        let shortWhole = await showsButton(short, isExpanded: true)
        let shortCut = await showsButton(short, isExpanded: false)
        let longWhole = await showsButton(long, isExpanded: true)
        let longCut = await showsButton(long, isExpanded: false)
        #expect(!shortWhole, "nothing to cut")
        #expect(!shortCut)
        #expect(longWhole, "Read Less")
        #expect(longCut, "Read More")
    }

    @Test("The button reads \"Read More\" while the words are cut and \"Read Less\" while they show whole")
    func expandableWords() {
        #expect(ViewAccessibility.Words.kit(ExpandableTextLook.buttonTitle(isExpanded: false)).english == "Read More")
        #expect(ViewAccessibility.Words.kit(ExpandableTextLook.buttonTitle(isExpanded: true)).english == "Read Less")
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
}
