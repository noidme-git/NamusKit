import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The grid template: its columns at each width and text size, what it writes of them, and the width of a card.
@MainActor
struct GridTemplateTests {
    @Test(
        "A grid writes how many columns it lays out: two on a phone, more on wide screens, one at accessibility sizes",
        arguments: [
            GridCase(width: 390, textSize: .large, columns: 2),
            GridCase(width: 820, textSize: .large, columns: 4),
            GridCase(width: 1_180, textSize: .large, columns: 5),
            GridCase(width: 1_180, textSize: .accessibility3, columns: 1)
        ]
    )
    func columns(of grid: GridCase) {
        let sink = InMemoryLogSink()
        _ = Stage(
            GridTemplate {
                ForEach(0..<6, id: \.self) { card in Text(verbatim: "\(LogCoverageTests.appText) \(card)") }
            }
            .frame(width: grid.width, height: 640)
            .environment(\.dynamicTypeSize, grid.textSize)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        )
        let written = sink.entries.filter { $0.category == GridTemplateEvents.category && $0.level == .debug }
        #expect(written.map(\.message) == ["columns count=\(grid.columns)"])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("A grid writes its columns again when the width changes how many fit")
    func columnsChange() {
        let sink = InMemoryLogSink()
        func grid(width: CGFloat) -> some View {
            GridTemplate { Text(verbatim: "Card") }
                .frame(width: width, height: 640)
                .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(grid(width: 390))
        stage.show(grid(width: 375))
        stage.show(grid(width: 820))
        let written = sink.entries.filter { $0.category == GridTemplateEvents.category && $0.level == .debug }
        #expect(written.map(\.message) == ["columns count=2", "columns count=4"])
    }

    @Test("A card is the width between the margins, less the gutters, shared by the columns")
    func cardWidth() {
        let phone = TemplateArrangement(
            width: 390,
            sizeClass: .compact,
            layout: .standard,
            stacksContent: false,
            hasSideColumn: false
        )
        // 390 - 32 - 12 = 346, in two columns.
        #expect(GridTemplateLook.cardWidth(phone) == 173)
        #expect(GridTemplateLook.columns(phone).count == 2)
        let stacked = TemplateArrangement(
            width: 390,
            sizeClass: .compact,
            layout: .standard,
            stacksContent: true,
            hasSideColumn: false
        )
        #expect(GridTemplateLook.cardWidth(stacked) == 358)
        #expect(GridTemplateLook.columns(stacked).count == 1)
    }
}

/// A grid's width and text size, and how many columns it must lay out.
struct GridCase: Sendable {
    let width: CGFloat
    let textSize: DynamicTypeSize
    let columns: Int
}
