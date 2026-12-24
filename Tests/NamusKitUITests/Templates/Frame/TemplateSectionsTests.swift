import SwiftUI
import Testing
@testable import NamusKitUI

/// The sections the templates share: a row's button drawn as the row and telling the template its place before its
/// own action, a header's or footer's buttons left as the app made them, a section seen once, rows counted across
/// sections, a header of one part read as a heading in both styles, and a plain section's rows built only near the
/// screen.
@MainActor
struct TemplateSectionsTests {
    @Test("A button in a row tells the template first, then runs its own action, once each")
    func tapOrder() {
        var calls: [String] = []
        TemplateSectionsLook.run(tapped: { calls.append("template") }, action: { calls.append("button") })
        #expect(calls == ["template", "button"])
    }

    @Test("A row's button reports the row's place where the template asks, and nothing where it doesn't")
    func tappedAtAPlace() throws {
        let reported = HeldValue([TemplateRowPosition]())
        let place = TemplateRowPosition(section: 1, index: 2)
        let tapped = try #require(TemplateSectionsLook.tapped(at: place) { reported.value.append($0) })
        tapped()
        #expect(reported.value == [place])
        #expect(TemplateSectionsLook.tapped(at: place, report: nil) == nil)
    }

    @Test("Drawn, a button in a row is drawn as the row, and tells the template the row's place as it runs")
    func rowButtonReportsItsPlace() throws {
        let reported = HeldValue([TemplateRowPosition]())
        let kept = KeptRowTaps()
        func list() -> some View {
            ScrollView {
                TemplateSectionList(
                    sections: Group {
                        Section {
                            Text(verbatim: "Wi-Fi")
                        }
                        Section {
                            Text(verbatim: "Version")
                            Text(verbatim: "Build")
                            Button {} label: { Text(verbatim: "Blocked") }
                        }
                    },
                    style: .grouped,
                    report: TemplateSectionReport(rowTapped: { reported.value.append($0) })
                )
            }
            .frame(width: 390, height: 640)
            .overlayPreferenceValue(TemplateRowTaps.self) { handles in
                kept.keep(handles)
            }
        }
        let stage = Stage(list())
        stage.show(list())
        // The one button, and what it calls as it runs, before its own action.
        #expect(kept.handles.count == 1)
        let tapped = try #require(kept.handles.first?.tap.tapped)
        tapped()
        #expect(reported.value == [TemplateRowPosition(section: 1, index: 2)])
        let applied = AppliedAccessibilityReading.values(in: list())
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count == 1)
    }

    @Test("Drawn, a header's or a footer's own button keeps the app's look and reports nothing: it isn't a row")
    func headerButtonsAreNotRows() {
        let kept = KeptRowTaps()
        let applied = AppliedAccessibilityReading.values(
            in: ScrollView {
                TemplateSectionList(
                    sections: Section {
                        Text(verbatim: "Fits well")
                    } header: {
                        Text(verbatim: "Reviews")
                        Button("See All") {}
                    } footer: {
                        Button("Learn More") {}
                    },
                    style: .plain,
                    report: TemplateSectionReport(rowTapped: { _ in })
                )
            }
            .frame(width: 390, height: 640)
            .overlayPreferenceValue(TemplateRowTaps.self) { handles in
                kept.keep(handles)
            }
        )
        #expect(!applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(kept.handles.isEmpty)
    }

    @Test("A section is sighted the first time any of it comes into view, and never again, nor going out of view")
    func firstSightings() throws {
        let seen = HeldValue(Set<Int>())
        let sighted = HeldValue([Int]())
        let report = TemplateSectionReport.firstSightings(seen: seen.binding) { section in
            sighted.value.append(section)
        }
        let visibility = try #require(report.sectionVisibility)
        visibility(1, false)
        visibility(0, true)
        visibility(1, true)
        visibility(0, false)
        visibility(0, true)
        #expect(sighted.value == [0, 1])
        #expect(seen.value == [0, 1])
        // A section seen before the template was drawn anew isn't sighted again.
        let redrawn = TemplateSectionReport.firstSightings(seen: seen.binding) { section in
            sighted.value.append(section)
        }
        redrawn.sectionVisibility?(1, true)
        #expect(sighted.value == [0, 1])
        #expect(report.rowTapped == nil)
    }

    @Test("The rows of every section are counted together")
    func rowCount() {
        #expect(TemplateSectionsLook.rowCount([]) == 0)
        #expect(TemplateSectionsLook.rowCount([4]) == 4)
        #expect(TemplateSectionsLook.rowCount([2, 0, 3]) == 5)
    }

    @Test("A grouped section's header is read as a heading, so the rotor moves from section to section")
    func groupedHeaderIsAHeading() {
        #expect(TemplateSectionsLook.heading.traits == .isHeader)
        let applied = Self.applied(
            Section {
                Text(verbatim: "Wi-Fi")
            } header: {
                Text(verbatim: "Network")
            },
            style: .grouped
        )
        #expect(applied.contains(TemplateSectionsLook.heading))
    }

    @Test("A header reads as a heading only where it's one part that doesn't read a heading of its own")
    func headingRule() {
        #expect(TemplateSectionsLook.readsAsHeading([false]))
        #expect(!TemplateSectionsLook.readsAsHeading([true]))
        #expect(!TemplateSectionsLook.readsAsHeading([false, false]))
        #expect(!TemplateSectionsLook.readsAsHeading([]))
    }

    @Test("Any of a section in view counts it as in view, so one many screens tall is still seen")
    func anyOfASection() {
        #expect(TemplateSectionsLook.visibleShare > 0)
        // A section ten thousand screens tall shows more than the share with one screen of it in view.
        #expect(TemplateSectionsLook.visibleShare < 1.0 / 10_000)
    }

    @Test(
        "A section headed by a section header keeps the header's own heading: its action isn't read as one",
        arguments: [TemplateSectionStyle.grouped, .plain]
    )
    func sectionHeaderKeepsItsHeading(style: TemplateSectionStyle) {
        let applied = Self.applied(
            Section {
                Text(verbatim: "Wi-Fi")
            } header: {
                SectionHeader(Text(verbatim: "Network"), actionTitle: Text(verbatim: "Edit")) {}
            },
            style: style
        )
        #expect(applied.filter { $0.traits.contains(.isHeader) } == [SectionHeaderLook.titleAccessibility])
    }

    @Test("A plain section's header of one part is read as a heading too, as a grouped one is")
    func plainHeaderIsAHeading() {
        let applied = Self.applied(
            Section {
                Text(verbatim: "Result")
            } header: {
                Text(verbatim: "Messages")
            },
            style: .plain
        )
        #expect(applied.contains(TemplateSectionsLook.heading))
    }

    @Test("A plain section's rows are built as they come near the screen: of 400 results, those on the first screen")
    func plainRowsBuiltNearTheScreen() {
        let built = HeldValue(Set<Int>())
        _ = Stage(
            ScrollView {
                TemplateSectionList(
                    sections: Section {
                        ForEach(0..<400, id: \.self) { row in
                            Text(verbatim: "Result \(row)")
                                .onAppear { built.value.insert(row) }
                        }
                    } header: {
                        Text(verbatim: "Messages")
                    },
                    style: .plain
                )
            }
            .frame(width: 390, height: 640)
        )
        #expect(built.value.contains(0))
        // A screen 640 points tall holds a few dozen rows, and a lazy stack builds a little beyond it.
        #expect(built.value.count < 100)
    }

    @Test("A grouped section's rows are built at once: a page of settings holds few")
    func groupedRowsBuiltAtOnce() {
        let built = HeldValue(Set<Int>())
        _ = Stage(
            ScrollView {
                TemplateSectionList(
                    sections: Section {
                        ForEach(0..<60, id: \.self) { row in
                            Text(verbatim: "Setting \(row)")
                                .onAppear { built.value.insert(row) }
                        }
                    },
                    style: .grouped
                )
            }
            .frame(width: 390, height: 640)
        )
        #expect(built.value == Set(0..<60))
    }

    /// What the sections the app gives, drawn in `style` in a scroll view a phone's size, applied for VoiceOver.
    private static func applied(_ sections: some View, style: TemplateSectionStyle) -> [ViewAccessibility] {
        AppliedAccessibilityReading.values(
            in: ScrollView {
                TemplateSectionList(sections: sections, style: style)
            }
            .frame(width: 390, height: 640)
        )
    }
}

/// Where a test keeps the taps the buttons in a drawn view's rows handed up, the last time it was drawn: what each
/// button calls as it runs, before its own action.
@MainActor
final class KeptRowTaps {
    /// The buttons' taps, in the order they're drawn.
    private(set) var handles: [TemplateRowTaps.Handle] = []

    /// Keeps `handles`, and returns nothing to draw.
    func keep(_ handles: [TemplateRowTaps.Handle]) -> Color {
        self.handles = handles
        return .clear
    }
}
