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
}
