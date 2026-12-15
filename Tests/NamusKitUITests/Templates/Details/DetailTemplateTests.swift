import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The detail template: each section written once as it first comes into view, its headers read as headings, and its
/// media's side in both directions.
@MainActor
struct DetailTemplateTests {
    @Test("A section is written the first time it comes into view, by its position, and never again")
    func sectionsOnce() {
        let sink = InMemoryLogSink()
        let events = DetailTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        var seen: Set<Int> = []
        DetailTemplateLook.section(1, isVisible: false, seen: &seen, events: events)
        DetailTemplateLook.section(0, isVisible: true, seen: &seen, events: events)
        DetailTemplateLook.section(1, isVisible: true, seen: &seen, events: events)
        DetailTemplateLook.section(0, isVisible: false, seen: &seen, events: events)
        DetailTemplateLook.section(0, isVisible: true, seen: &seen, events: events)
        #expect(seen == [0, 1])
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "sectionVisible index=0"),
            LogCoverageTests.Written(.notice, "sectionVisible index=1")
        ])
        #expect(Set(sink.entries.map(\.category)) == [DetailTemplateEvents.category])
    }

    @Test("A section's header is read as a heading, so the rotor moves from section to section")
    func headersAreHeadings() {
        #expect(DetailTemplateLook.sectionHeader.traits == .isHeader)
        let applied = AppliedAccessibilityReading.values(
            in: DetailTemplate {
                Section {
                    Text(verbatim: "Cotton")
                } header: {
                    Text(verbatim: "Details")
                }
            }
            .frame(width: 390, height: 640)
        )
        #expect(applied.contains(DetailTemplateLook.sectionHeader))
    }

    @Test("A detail screen drawn under a log writes its phase and the section in view, and nothing of the app's words")
    func drawn() {
        let sink = InMemoryLogSink()
        _ = Stage(
            DetailTemplate {
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                } header: {
                    Text(verbatim: LogCoverageTests.appText)
                }
            } media: {
                Text(verbatim: LogCoverageTests.appText)
            } header: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .notice))
        )
        let written = sink.entries.filter { $0.category == DetailTemplateEvents.category }
        let first = written.first.map(LogCoverageTests.Written.init)
        #expect(first == LogCoverageTests.Written(.notice, "appeared phase=loaded"))
        #expect(written.map(\.message).filter { $0.hasPrefix("sectionVisible") } == ["sectionVisible index=0"])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test(
        "On a wide screen the media sits at the leading side: the left, or the right right to left",
        arguments: ComponentDirection.directions
    )
    func mediaLeads(direction: LayoutDirection) throws {
        let marker: SRGBColor = 0xFF00FF
        let detail = DetailTemplate {
            Section { Text(verbatim: "Cotton") }
        } media: {
            Rectangle()
                .fill(Color(marker))
                .frame(height: 200)
        }
        .frame(width: 1_024, height: 480)
        try ComponentDirection.expect(marker, isLeading: true, in: detail, family: .solid, direction: direction)
    }

    @Test("On a phone the media sits above the rest, across the whole width")
    func mediaAboveOnAPhone() throws {
        let marker: SRGBColor = 0xFF00FF
        let detail = DetailTemplate {
            Section { Text(verbatim: "Cotton") }
        } media: {
            Rectangle()
                .fill(Color(marker))
                .frame(height: 200)
        }
        .frame(width: 390, height: 640)
        let pixels = try ComponentDirection.draw(detail, in: .solid, direction: .leftToRight)
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.colour(column: column, row: row).colour == marker }
        }
        // Drawn at twice the size, with 8 points of padding at each side: the media spans the template's width.
        #expect(columns.first == 16)
        #expect(columns.last == pixels.width - 17)
    }
}
