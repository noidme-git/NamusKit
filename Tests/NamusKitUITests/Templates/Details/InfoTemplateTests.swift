import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The info template: its sections written once each, its title read as a heading, its action tiles in one row or two,
/// leading in both directions, and its destructive actions after everything else.
@MainActor
struct InfoTemplateTests {
    @Test("Each section is written the first time it comes into view, by its position, and never the app's words")
    func sectionsOnce() {
        let sink = InMemoryLogSink()
        func info(subtitle: String) -> some View {
            InfoTemplate(LogCoverageTests.appText, subtitle: Text(verbatim: subtitle)) {
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                } header: {
                    Text(verbatim: LogCoverageTests.appText)
                }
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                }
            } destructive: {
                Button(LogCoverageTests.appText, role: .destructive) {}
            }
            .frame(width: 390, height: 900)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(info(subtitle: LogCoverageTests.appText))
        stage.show(info(subtitle: "\(LogCoverageTests.appText) again"))
        let written = sink.entries.filter { $0.category == InfoTemplateEvents.category }
        let first = written.first.map(LogCoverageTests.Written.init)
        #expect(first == LogCoverageTests.Written(.notice, "appeared phase=loaded"))
        // Once each, in the order SwiftUI reports them; the destructive actions aren't one of the app's sections.
        #expect(written.map(\.message).filter { $0.hasPrefix("sectionVisible") }.sorted() == [
            "sectionVisible index=0", "sectionVisible index=1"
        ])
        #expect(written.allSatisfy { $0.level == .notice })
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("A section taller than four screens is written once its top comes into view")
    func tallSectionSeen() {
        let sink = InMemoryLogSink()
        _ = Stage(
            InfoTemplate(LogCoverageTests.appText) {
                Section {
                    Color.clear
                        .frame(height: 2_800)
                } header: {
                    Text(verbatim: LogCoverageTests.appText)
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .notice))
        )
        let written = sink.entries.filter { $0.category == InfoTemplateEvents.category }.map(\.message)
        #expect(written.filter { $0.hasPrefix("sectionVisible") } == ["sectionVisible index=0"])
    }

    @Test("The events write a section by its position, at notice, under the info template's category")
    func sectionEntry() {
        let sink = InMemoryLogSink()
        InfoTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug)).sectionVisible(index: 2)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "sectionVisible index=2")
        ])
        #expect(sink.entries.map(\.category) == [InfoTemplateEvents.category])
    }

    @Test("The title is read as a heading, the first thing on the page")
    func titleIsAHeading() {
        #expect(InfoTemplateLook.title.traits == .isHeader)
        let applied = AppliedAccessibilityReading.values(
            in: InfoTemplate(String("Asha Rao")) {
                Section { Text(verbatim: "Mute") }
            }
            .frame(width: 390, height: 640)
        )
        #expect(applied.contains(InfoTemplateLook.title))
    }

    @Test("The navigation bar leaves its title out while the header shows it, and shows it once it has scrolled away")
    func barTitle() {
        #expect(InfoTemplateLook.barTitleRemoved(phase: .loaded, isTitleInView: true))
        #expect(!InfoTemplateLook.barTitleRemoved(phase: .loaded, isTitleInView: false))
        #expect(InfoTemplateLook.barTitleRemoved(phase: .offline(lastUpdated: nil), isTitleInView: true))
        // Loading or failed, the header isn't drawn, so the bar shows the title.
        #expect(!InfoTemplateLook.barTitleRemoved(phase: .loading, isTitleInView: true))
        #expect(!InfoTemplateLook.barTitleRemoved(phase: .failed, isTitleInView: true))
    }

    @Test(
        "The action tiles share one row, and wrap to two rows at accessibility text sizes",
        arguments: [
            TileCase(count: 4, stacksContent: false, columns: 4),
            TileCase(count: 4, stacksContent: true, columns: 2),
            TileCase(count: 3, stacksContent: true, columns: 2),
            TileCase(count: 5, stacksContent: true, columns: 3),
            TileCase(count: 1, stacksContent: true, columns: 1),
            TileCase(count: 0, stacksContent: false, columns: 1)
        ]
    )
    func actionColumns(of tiles: TileCase) {
        #expect(InfoTemplateLook.actionColumns(count: tiles.count, stacksContent: tiles.stacksContent) == tiles.columns)
    }

    @Test("At an accessibility text size the third of four tiles goes under the first; at the default, beside it")
    func tilesWrap() throws {
        func rows(at textSize: DynamicTypeSize) throws -> (first: ClosedRange<Int>, third: ClosedRange<Int>) {
            let info = InfoTemplate(String("Asha Rao")) {
                Section { Text(verbatim: "Mute") }
            } actions: {
                Self.tile(ComponentDirection.red)
                Self.tile(ComponentDirection.blue)
                Self.tile(Self.green)
                Self.tile(Self.yellow)
            }
            .frame(width: 390, height: 900)
            .environment(\.dynamicTypeSize, textSize)
            let pixels = try ComponentDirection.draw(info, in: .solid, direction: .leftToRight)
            return (
                try #require(Self.rows(of: ComponentDirection.red, in: pixels)),
                try #require(Self.rows(of: Self.green, in: pixels))
            )
        }
        let standard = try rows(at: .large)
        #expect(standard.first.overlaps(standard.third))
        let large = try rows(at: .accessibility3)
        #expect(large.third.lowerBound > large.first.upperBound)
    }

    @Test(
        "The first action tile leads: on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func tilesLead(direction: LayoutDirection) throws {
        let info = InfoTemplate(String("Asha Rao")) {
            Section { Text(verbatim: "Mute") }
        } actions: {
            Self.tile(ComponentDirection.red)
            Self.tile(ComponentDirection.blue)
        }
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: info,
            family: .solid,
            direction: direction
        )
    }

    @Test("Action tiles the app leaves out through an `if` that's false take no room, as no tiles do")
    func actionsLeftOutByContent() throws {
        let showsActions = false
        func sectionRows(@ViewBuilder actions: () -> some View) throws -> ClosedRange<Int>? {
            let info = InfoTemplate(String("Asha Rao")) {
                Section {
                    Rectangle().fill(Color(ComponentDirection.red)).frame(height: 24)
                }
            } actions: {
                actions()
            }
            .frame(width: 390, height: 640)
            let pixels = try ComponentDirection.draw(info, in: .solid, direction: .leftToRight)
            return Self.rows(of: ComponentDirection.red, in: pixels)
        }
        let leftOut = try #require(try sectionRows {
            if showsActions {
                Self.tile(ComponentDirection.blue)
            }
        })
        let none = try #require(try sectionRows { EmptyView() })
        #expect(leftOut == none, "the section sits where it does with no tiles")
    }

    @Test("The destructive actions come last, under every section")
    func destructiveLast() throws {
        let info = InfoTemplate(String("Asha Rao")) {
            Section {
                Rectangle().fill(Color(ComponentDirection.red)).frame(height: 24)
            }
            Section {
                Rectangle().fill(Color(Self.green)).frame(height: 24)
            }
        } destructive: {
            Rectangle().fill(Color(ComponentDirection.blue)).frame(height: 24)
        }
        .frame(width: 390, height: 900)
        let pixels = try ComponentDirection.draw(info, in: .solid, direction: .leftToRight)
        let first = try #require(Self.rows(of: ComponentDirection.red, in: pixels))
        let second = try #require(Self.rows(of: Self.green, in: pixels))
        let destructive = try #require(Self.rows(of: ComponentDirection.blue, in: pixels))
        #expect(first.upperBound < second.lowerBound)
        #expect(second.upperBound < destructive.lowerBound)
    }

    /// A colour no theme draws with: the third probe.
    static let green = SRGBColor(red: 0, green: 255, blue: 0)
    /// A colour no theme draws with: the fourth probe.
    static let yellow = SRGBColor(red: 255, green: 255, blue: 0)

    /// A tile drawn in `colour` alone, standing for an action tile.
    static func tile(_ colour: SRGBColor) -> some View {
        Rectangle()
            .fill(Color(colour))
            .frame(width: 40, height: 40)
    }

    /// The rows of pixels `colour` is drawn in, from the first to the last; nil where it isn't drawn.
    static func rows(of colour: SRGBColor, in pixels: Pixels) -> ClosedRange<Int>? {
        let rows = (0..<pixels.height).filter { row in
            (0..<pixels.width).contains { column in pixels.shows(colour, column: column, row: row) }
        }
        guard let first = rows.first, let last = rows.last else { return nil }
        return first...last
    }
}

/// How many action tiles an info page has, at a text size where the theme stacks content or not, and how many
/// columns they must take.
struct TileCase: Sendable {
    let count: Int
    let stacksContent: Bool
    let columns: Int
}
