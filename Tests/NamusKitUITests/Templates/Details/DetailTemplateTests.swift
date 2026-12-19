import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The detail template: each section written as it first comes into view, which the shared sections decide
/// (``TemplateSectionsTests``), its headers read as headings, and its media's side in both directions.
@MainActor
struct DetailTemplateTests {
    @Test("Each section is written the first time it comes into view, by its position, and never again")
    func sectionsOnce() {
        let sink = InMemoryLogSink()
        func detail(header: String) -> some View {
            DetailTemplate {
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                }
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                }
            } header: {
                Text(verbatim: header)
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(detail(header: "A"))
        // Drawn anew, as the app's header changes: both sections stay in view, and nothing more is written.
        stage.show(detail(header: "B"))
        let written = sink.entries.filter { $0.category == DetailTemplateEvents.category }.map(\.message)
        // Once each, in the order SwiftUI reports them.
        #expect(written.filter { $0.hasPrefix("sectionVisible") }.sorted() == [
            "sectionVisible index=0", "sectionVisible index=1"
        ])
    }

    @Test("A section's header is read as a heading, so the rotor moves from section to section")
    func headersAreHeadings() {
        #expect(TemplateSectionsLook.heading.traits == .isHeader)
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
        #expect(applied.contains(TemplateSectionsLook.heading))
    }

    @Test("A section headed by a section header keeps the header's own heading: its action isn't read as one")
    func headerWithAction() {
        let applied = AppliedAccessibilityReading.values(
            in: DetailTemplate {
                Section {
                    Text(verbatim: "Fits well")
                } header: {
                    SectionHeader(Text(verbatim: "Reviews"), count: 120, actionTitle: Text(verbatim: "See all")) {}
                }
            }
            .frame(width: 390, height: 640)
        )
        #expect(applied.filter { $0.traits.contains(.isHeader) } == [SectionHeaderLook.titleAccessibility])
    }

    @Test("A header of several parts isn't made a heading: each part reads as the app made it")
    func headerOfParts() {
        let applied = AppliedAccessibilityReading.values(
            in: DetailTemplate {
                Section {
                    Text(verbatim: "Fits well")
                } header: {
                    Text(verbatim: "Reviews")
                    Button("See all") {}
                }
            }
            .frame(width: 390, height: 640)
        )
        #expect(!applied.contains { $0.traits.contains(.isHeader) })
    }

    @Test("A section taller than four screens is written once its top comes into view, and one below it isn't yet")
    func tallSectionSeen() {
        let sink = InMemoryLogSink()
        _ = Stage(
            DetailTemplate {
                Section {
                    Color.clear
                        .frame(height: 2_800)
                } header: {
                    Text(verbatim: LogCoverageTests.appText)
                }
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                } header: {
                    Text(verbatim: LogCoverageTests.appText)
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .notice))
        )
        let written = sink.entries.filter { $0.category == DetailTemplateEvents.category }.map(\.message)
        #expect(written.filter { $0.hasPrefix("sectionVisible") } == ["sectionVisible index=0"])
    }

    @Test("Media the app leaves empty takes no side column: the sections keep the readable width in the middle")
    func emptyMedia() throws {
        let showsMedia = false
        let detail = DetailTemplate {
            Section {
                TemplateDrawing.bar(ComponentDirection.red)
            }
        } media: {
            if showsMedia {
                TemplateDrawing.bar(ComponentDirection.blue)
            }
        }
        .frame(width: 1_180, height: 400)
        // 1,180 points, the 672-point readable width in the middle.
        #expect(try TemplateDrawing.draw(detail).columnSpan(showing: ComponentDirection.red) == 254...925)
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
