import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A section that collapses: its header a disclosure row that opens and closes it, closed while the app's binding is
/// false, each toggle written by the section's place and whether it opened, never by its words.
extension SettingsTemplateTests {
    /// A page of two sections, the second collapsible under `isExpanded`; with `searchText`, a page people search,
    /// whose sections hold the rows the app found.
    @ViewBuilder
    static func collapsingSettings(
        isExpanded: Binding<Bool>,
        hasHeader: Bool = true,
        searchText: String? = nil
    ) -> some View {
        if let searchText {
            SettingsTemplate(searchText: .constant(searchText)) {
                collapsingSections(isExpanded: isExpanded, hasHeader: hasHeader)
            }
            .frame(width: 390, height: 640)
        } else {
            SettingsTemplate {
                collapsingSections(isExpanded: isExpanded, hasHeader: hasHeader)
            }
            .frame(width: 390, height: 640)
        }
    }

    /// Two sections, the second collapsible under `isExpanded`, a toggle its row.
    @ViewBuilder
    static func collapsingSections(isExpanded: Binding<Bool>, hasHeader: Bool) -> some View {
        Section {
            Text(verbatim: LogCoverageTests.appText)
        } header: {
            Text(verbatim: LogCoverageTests.appText)
        }
        Section {
            Toggle(isOn: .constant(true)) { Text(verbatim: LogCoverageTests.appText) }
                .toggleStyle(.selectionMark)
        } header: {
            if hasHeader {
                Text(verbatim: LogCoverageTests.appText)
            }
        } footer: {
            Text(verbatim: LogCoverageTests.appText)
        }
        .collapsibleSection(isExpanded: isExpanded)
    }

    @Test("A collapsible section starts closed where the app's binding is: a collapsed header, its rows not drawn")
    func collapsedSection() {
        let applied = AppliedAccessibilityReading.values(in: Self.collapsingSettings(isExpanded: .constant(false)))
        #expect(applied.contains(DisclosureRowLook.accessibility(isExpanded: false)))
        #expect(!applied.contains(DisclosureRowLook.accessibility(isExpanded: true)))
        // Its rows, and the content group VoiceOver moves into, aren't drawn while it's closed: one group fewer than
        // open, as the frame is a group too.
        let opened = AppliedAccessibilityReading.values(in: Self.collapsingSettings(isExpanded: .constant(true)))
        let groups = { (values: [ViewAccessibility]) in values.filter { $0 == DisclosureRowLook.contentAccessibility } }
        #expect(groups(applied).count + 1 == groups(opened).count)
        #expect(!applied.contains(SelectionMarkToggleLook.accessibility(isOn: true)))
        // Both headers still read as headings, so the rotor moves from section to section.
        #expect(applied.filter { $0 == TemplateSectionsLook.heading }.count == 2)
    }

    @Test("Opened, the section's rows show under its header, in a group VoiceOver moves into")
    func expandedSection() {
        let applied = AppliedAccessibilityReading.values(in: Self.collapsingSettings(isExpanded: .constant(true)))
        #expect(applied.contains(DisclosureRowLook.accessibility(isExpanded: true)))
        #expect(applied.contains(DisclosureRowLook.contentAccessibility))
        #expect(applied.contains(SelectionMarkToggleLook.accessibility(isOn: true)))
    }

    @Test("A section with no header can't collapse, as nothing would name it: its rows show as a section's do")
    func noHeaderNoCollapse() {
        let applied = AppliedAccessibilityReading.values(
            in: Self.collapsingSettings(isExpanded: .constant(false), hasHeader: false)
        )
        #expect(!applied.contains(DisclosureRowLook.accessibility(isExpanded: false)))
        #expect(applied.contains(SelectionMarkToggleLook.accessibility(isOn: true)))
    }

    @Test("A section's toggle reaches the app's binding, and the report hears it once, with the section's place")
    func toggleReported() {
        var isExpanded = false
        var heard: [String] = []
        let report = TemplateSectionReport(sectionToggled: { section, opened in heard.append("\(section) \(opened)") })
        let expansion = TemplateSectionsLook.expansion(
            Binding(get: { isExpanded }, set: { isExpanded = $0 }),
            section: 1,
            report: report
        )
        expansion.wrappedValue = true
        #expect(isExpanded)
        // Set to what it already is, as SwiftUI may: nothing new to hear.
        expansion.wrappedValue = true
        expansion.wrappedValue = false
        #expect(!isExpanded)
        #expect(heard == ["1 true", "1 false"])
    }

    @Test("A section opened or closed is written at info by its place and whether it opened, never by its words")
    func sectionToggledWritten() throws {
        let sink = InMemoryLogSink()
        let report = SettingsTemplateLook.report(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let toggled = try #require(report.sectionToggled)
        toggled(1, false)
        toggled(1, true)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "sectionToggled section=1 isExpanded=false"),
            LogCoverageTests.Written(.info, "sectionToggled section=1 isExpanded=true")
        ])
        #expect(sink.entries.map(\.category) == Array(repeating: SettingsTemplateEvents.category, count: 2))
    }

    /// A search drew a closed section's header alone: a row the app found in it never showed, though the search counted
    /// it, so the empty state didn't show either.
    @Test("While people search, a closed section shows the rows found in it as a plain section, its binding untouched")
    func searchShowsClosedSections() {
        let isExpanded = HeldValue(false)
        let applied = AppliedAccessibilityReading.values(
            in: Self.collapsingSettings(isExpanded: isExpanded.binding, searchText: "developer")
        )
        #expect(applied.contains(SelectionMarkToggleLook.accessibility(isOn: true)), "the row found")
        #expect(!applied.contains(DisclosureRowLook.accessibility(isExpanded: false)), "no header to open first")
        #expect(!applied.contains(DisclosureRowLook.accessibility(isExpanded: true)))
        // Each header still reads as a heading, so the rotor moves from section to section.
        #expect(applied.filter { $0 == TemplateSectionsLook.heading }.count == 2)
        // Closed again as it was once the search ends.
        #expect(!isExpanded.value)
        let after = AppliedAccessibilityReading.values(
            in: Self.collapsingSettings(isExpanded: isExpanded.binding, searchText: "")
        )
        #expect(after.contains(DisclosureRowLook.accessibility(isExpanded: false)))
    }

    /// The toggle was proven only through the binding's helper and the report's seam, so a header given the app's
    /// binding straight would have written nothing, with every test green.
    @Test("Activating the drawn header, as VoiceOver does, opens the section through the app's binding, by its place")
    func drawnToggle() throws {
        let log = ComponentLog()
        let isExpanded = HeldValue(false)
        let drawn = DrawnAccessibility(Self.collapsingSettings(isExpanded: isExpanded.binding).log(log.log))
        try drawn.activate { $0 == DisclosureRowLook.accessibility(isExpanded: false) }
        #expect(isExpanded.value)
        let own = log.sink.entries
            .filter { $0.category == SettingsTemplateEvents.category && $0.message.hasPrefix("sectionToggled") }
            .map(LogCoverageTests.Written.init)
        #expect(own == [LogCoverageTests.Written(.info, "sectionToggled section=1 isExpanded=true")])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test(
        "At the largest text size and right to left, a collapsible section's header is still its disclosure row",
        arguments: [LayoutDirection.leftToRight, .rightToLeft]
    )
    func largestTextAndDirections(direction: LayoutDirection) {
        let applied = AppliedAccessibilityReading.values(
            in: Self.collapsingSettings(isExpanded: .constant(true))
                .environment(\.dynamicTypeSize, .accessibility5)
                .environment(\.layoutDirection, direction)
        )
        #expect(applied.contains(DisclosureRowLook.accessibility(isExpanded: true)))
        #expect(applied.contains(SelectionMarkToggleLook.accessibility(isOn: true)))
    }
}
