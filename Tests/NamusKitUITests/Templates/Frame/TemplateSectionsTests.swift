import SwiftUI
import Testing
@testable import NamusKitUI

/// The sections the templates share: a row's tap told before its own action, a section seen once, rows counted across
/// sections, and a grouped header read as a heading, where a plain one is drawn as the app made it.
@MainActor
struct TemplateSectionsTests {
    @Test("A button in a row tells the template first, then runs its own action, once each")
    func tapOrder() {
        var calls: [String] = []
        TemplateSectionsLook.run(tapped: { calls.append("template") }, action: { calls.append("button") })
        #expect(calls == ["template", "button"])
    }

    @Test("A section is sighted the first time it comes into view, and never again, nor going out of view")
    func firstSighting() {
        var seen: Set<Int> = []
        #expect(!TemplateSectionsLook.firstSighting(1, isVisible: false, seen: &seen))
        #expect(TemplateSectionsLook.firstSighting(0, isVisible: true, seen: &seen))
        #expect(TemplateSectionsLook.firstSighting(1, isVisible: true, seen: &seen))
        #expect(!TemplateSectionsLook.firstSighting(0, isVisible: false, seen: &seen))
        #expect(!TemplateSectionsLook.firstSighting(0, isVisible: true, seen: &seen))
        #expect(seen == [0, 1])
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
        let applied = AppliedAccessibilityReading.values(
            in: ScrollView {
                Group(sections: Section {
                    Text(verbatim: "Wi-Fi")
                } header: {
                    Text(verbatim: "Network")
                }) { sections in
                    TemplateSectionList(sections: sections, style: .grouped)
                }
            }
            .frame(width: 390, height: 640)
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

    @Test("A grouped section headed by a section header keeps the header's own heading: its action isn't read as one")
    func groupedSectionHeader() {
        let applied = AppliedAccessibilityReading.values(
            in: ScrollView {
                Group(sections: Section {
                    Text(verbatim: "Wi-Fi")
                } header: {
                    SectionHeader(Text(verbatim: "Network"), actionTitle: Text(verbatim: "Edit")) {}
                }) { sections in
                    TemplateSectionList(sections: sections, style: .grouped)
                }
            }
            .frame(width: 390, height: 640)
        )
        #expect(applied.filter { $0.traits.contains(.isHeader) } == [SectionHeaderLook.titleAccessibility])
    }

    @Test("A plain section's header is drawn as the app made it, so a header's own action isn't read as a heading")
    func plainHeaderAsDrawn() {
        let applied = AppliedAccessibilityReading.values(
            in: ScrollView {
                Group(sections: Section {
                    Text(verbatim: "Result")
                } header: {
                    Text(verbatim: "Messages")
                }) { sections in
                    TemplateSectionList(sections: sections, style: .plain)
                }
            }
            .frame(width: 390, height: 640)
        )
        #expect(!applied.contains(TemplateSectionsLook.heading))
    }
}
