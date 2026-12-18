import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The list template: the rows it counts, what it writes as they change, and its side column's side in both
/// directions.
@MainActor
struct ListTemplateTests {
    @Test("A list counts the app's rows in every section, never its pinned rows, header or summary")
    func rowCount() {
        #expect(ListTemplateLook.rowCount([]) == 0)
        #expect(ListTemplateLook.rowCount([3]) == 3)
        #expect(ListTemplateLook.rowCount([2, 0, 5]) == 7)
    }

    @Test("A list drawn under a log writes how many rows it shows as it appears and as they change, at debug")
    func drawnRowCount() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        func list(days: [Int]) -> some View {
            ListTemplate {
                ForEach(days, id: \.self) { day in
                    Section {
                        ForEach(0..<day, id: \.self) { row in
                            Text(verbatim: "\(LogCoverageTests.appText) \(row)")
                        }
                    } header: {
                        Text(verbatim: LogCoverageTests.appText)
                    }
                }
            } pinnedRows: {
                Text(verbatim: LogCoverageTests.appText)
            } header: {
                Text(verbatim: LogCoverageTests.appText)
            } summary: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 640)
            .log(log)
        }
        let stage = Stage(list(days: [2, 3]))
        stage.show(list(days: [2, 3, 4]))
        let counts = sink.entries
            .filter { $0.category == ListTemplateEvents.category && $0.level == .debug }
            .map(\.message)
        #expect(counts == ["rowCount count=5", "rowCount count=9"])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("A list writes nothing about its rows while it loads, is empty or failed")
    func noRowsWithoutContent() {
        for phase in [ContentPhase.loading, .empty, .failed] {
            let sink = InMemoryLogSink()
            _ = Stage(
                ListTemplate(phase: phase) {
                    ForEach(0..<3, id: \.self) { row in Text(verbatim: "\(row)") }
                }
                .frame(width: 390, height: 640)
                .log(Log(category: "app", sink: sink, minimumLevel: .debug))
            )
            #expect(!sink.entries.contains { $0.message.hasPrefix("rowCount") }, "\(phase)")
        }
    }

    @Test("A list shown failed writes a warning, never an error: the failure is the app's")
    func noErrors() {
        let sink = InMemoryLogSink()
        _ = Stage(
            ListTemplate(phase: .failed) { Text(verbatim: "Row") }
                .frame(width: 390, height: 640)
                .log(Log(category: "app", sink: sink, minimumLevel: .warning))
        )
        #expect(sink.entries.map(\.level) == [.warning])
    }

    @Test(
        "On a wide screen the summary sits at the trailing side: the right, or the left right to left",
        arguments: ComponentDirection.directions
    )
    func summaryTrails(direction: LayoutDirection) throws {
        let marker: SRGBColor = 0xFF00FF
        let list = ListTemplate {
            Text(verbatim: "Row")
        } summary: {
            Rectangle()
                .fill(Color(marker))
                .frame(height: 120)
        }
        .frame(width: 820, height: 480)
        try ComponentDirection.expect(marker, isLeading: false, in: list, family: .solid, direction: direction)
    }

    @Test("A pull to refresh writes the pull, then runs the app's refresh: the action the template's content is given")
    func refreshThroughTheTemplate() async throws {
        let sink = InMemoryLogSink()
        let kept = KeptRefresh()
        let refreshes = RefreshCount()
        let refresh: @MainActor () async -> Void = { refreshes.count += 1 }
        _ = Stage(
            ListTemplate(refresh: refresh) {
                Text(verbatim: LogCoverageTests.appText)
            } filters: {
                RefreshReader(kept: kept)
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .info))
        )
        // The rows' own environment holds the same action; a list's rows aren't drawn off screen on the Mac, so the
        // filters, inside the same pull to refresh, read it.
        let pull = try #require(kept.action)
        await pull()
        #expect(refreshes.count == 1)
        let written = sink.entries.filter { $0.category == ListTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init).last == LogCoverageTests.Written(.info, "refreshPulled"))
    }

    #if os(macOS)
    @Test("A section's header lines up with its rows, at the rows' inset, wherever the system keeps its own edge")
    func headerLinesUpWithRows() throws {
        let list = ListTemplate {
            Section {
                TemplateDrawing.bar(ComponentDirection.blue)
            } header: {
                TemplateDrawing.bar(ComponentDirection.red)
            }
        }
        let pixels = try TemplateDrawing.drawInWindow(list, size: CGSize(width: 1_180, height: 400))
        let header = try #require(pixels.columnSpan(showing: ComponentDirection.red))
        let row = try #require(pixels.columnSpan(showing: ComponentDirection.blue))
        #expect(header.lowerBound == row.lowerBound)
        #expect(header.upperBound == row.upperBound)
    }

    @Test("On a phone the summary is a row above the rows, at their inset")
    func summaryAboveTheRows() throws {
        let list = ListTemplate {
            TemplateDrawing.bar(ComponentDirection.red)
        } summary: {
            TemplateDrawing.bar(ComponentDirection.blue)
        }
        let pixels = try TemplateDrawing.drawInWindow(list, size: CGSize(width: 390, height: 640))
        let summary = try #require(pixels.rowSpan(showing: ComponentDirection.blue))
        let row = try #require(pixels.rowSpan(showing: ComponentDirection.red))
        #expect(summary.upperBound < row.lowerBound)
        let summaryColumns = pixels.columnSpan(showing: ComponentDirection.blue)
        #expect(summaryColumns == pixels.columnSpan(showing: ComponentDirection.red))
    }

    @Test("At accessibility text sizes the filters are the first row, scrolling with the rows, rather than pinned")
    func filtersScrollAtLargeText() throws {
        func list(showsFilters: Bool) -> some View {
            ListTemplate {
                TemplateDrawing.bar(ComponentDirection.red)
            } filters: {
                if showsFilters {
                    TemplateDrawing.bar(ComponentDirection.blue)
                }
            }
            .environment(\.dynamicTypeSize, .accessibility5)
        }
        let size = CGSize(width: 390, height: 640)
        let plain = try TemplateDrawing.drawInWindow(list(showsFilters: false), size: size)
        let filtered = try TemplateDrawing.drawInWindow(list(showsFilters: true), size: size)
        let firstRow = try #require(plain.rowSpan(showing: ComponentDirection.red))
        let filters = try #require(filtered.rowSpan(showing: ComponentDirection.blue))
        #expect(filters.lowerBound == firstRow.lowerBound)
    }

    @Test(
        "At accessibility text sizes the filters stay on screen while the rows load, are none or failed, above them",
        arguments: [ContentPhase.loading, .empty, .failed]
    )
    func filtersStayWithoutRows(phase: ContentPhase) throws {
        let list = ListTemplate(phase: phase) {
            Text(verbatim: "Row")
        } filters: {
            TemplateDrawing.bar(ComponentDirection.blue)
        } empty: {
            TemplateDrawing.bar(ComponentDirection.red)
        } failure: {
            TemplateDrawing.bar(ComponentDirection.red)
        }
        .environment(\.dynamicTypeSize, .accessibility5)
        let pixels = try TemplateDrawing.drawInWindow(list, size: CGSize(width: 390, height: 640))
        let filters = try #require(pixels.rowSpan(showing: ComponentDirection.blue), "\(phase): no filters")
        guard phase != .loading else { return }
        let content = try #require(pixels.rowSpan(showing: ComponentDirection.red), "\(phase): no app content")
        #expect(filters.upperBound < content.lowerBound, "\(phase)")
    }
    #endif

    @Test("Rows are chosen only while the app says the list is editing: outside it a tap runs the row's own action")
    func choosesOnlyWhileEditing() {
        let chosen = ChosenRows()
        let selection = Binding(get: { chosen.ids }, set: { chosen.ids = $0 })
        #expect(ListTemplateLook.selection(selection, isEditing: false) == nil)
        let editing = ListTemplateLook.selection(selection, isEditing: true)
        editing?.wrappedValue = [3]
        #expect(chosen.ids == [3])
        #expect(ListTemplateLook.selection(Binding<Set<Int>>?.none, isEditing: true) == nil)
    }
}

/// Keeps the refresh action a view is given, as a pull to refresh runs it.
@MainActor
private final class KeptRefresh {
    var action: RefreshAction?
}

/// The rows an app holds as chosen.
@MainActor
private final class ChosenRows {
    var ids: Set<Int> = []
}

/// How many times an app's refresh ran.
@MainActor
private final class RefreshCount {
    var count = 0
}

/// Reads the refresh action its environment holds into `kept`, as the system's pull to refresh does.
private struct RefreshReader: View {
    let kept: KeptRefresh

    @Environment(\.refresh) private var refresh

    var body: some View {
        Text(verbatim: "All orders")
            .onAppear {
                kept.action = refresh
            }
    }
}
