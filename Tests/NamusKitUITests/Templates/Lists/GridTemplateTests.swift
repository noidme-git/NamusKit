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

    @Test("A grid whose request brought nothing asks again when its end comes into view again, as after a refresh")
    func asksAgainAfterNothingCame() async {
        let sink = InMemoryLogSink()
        let gate = LoadGate(isOpen: true)
        let loadMore: @MainActor () async -> Void = { await gate.load() }
        func grid(_ phase: ContentPhase) -> some View {
            GridTemplate(phase: phase, loadMore: loadMore) {
                ForEach(0..<4, id: \.self) { card in Text(verbatim: "\(LogCoverageTests.appText) \(card)") }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(grid(.loaded))
        await settle()
        // A pull to refresh brings back the same four cards.
        stage.show(grid(.loading))
        stage.show(grid(.loaded))
        await settle()
        #expect(Self.requests(in: sink) == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
        #expect(gate.finished == 2)
    }

    @Test("A card that arrives while a request runs neither cancels it nor starts another")
    func requestRunsOn() async {
        let sink = InMemoryLogSink()
        let gate = LoadGate()
        let loadMore: @MainActor () async -> Void = { await gate.load() }
        func grid(cards: Int) -> some View {
            GridTemplate(loadMore: loadMore) {
                ForEach(0..<cards, id: \.self) { card in Text(verbatim: "\(LogCoverageTests.appText) \(card)") }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(grid(cards: 4))
        await settle()
        stage.show(grid(cards: 5))
        await settle()
        gate.open()
        await settle()
        #expect(Self.requests(in: sink) == ["loadMoreRequested request=1"])
        #expect(gate.started == 1)
        #expect(gate.finished == 1)
        #expect(gate.cancelled == 0)
    }

    @Test("Filters the app leaves empty pin no bar: the cards draw where they do with no filters")
    func emptyFilters() throws {
        let showsFilters = false
        let filtered = GridTemplate {
            TemplateDrawing.bar(ComponentDirection.red)
        } filters: {
            if showsFilters {
                Text(verbatim: "Size")
            }
        }
        .frame(width: 390, height: 640)
        let plain = GridTemplate {
            TemplateDrawing.bar(ComponentDirection.red)
        }
        .frame(width: 390, height: 640)
        let card = try #require(try TemplateDrawing.draw(plain).rows(showing: ComponentDirection.red))
        #expect(try TemplateDrawing.draw(filtered).rows(showing: ComponentDirection.red) == card)
    }

    @Test("At accessibility text sizes the filters scroll with the cards, where the first card would start")
    func filtersScrollAtLargeText() throws {
        func grid(showsFilters: Bool) -> some View {
            GridTemplate {
                TemplateDrawing.bar(ComponentDirection.red)
            } filters: {
                if showsFilters {
                    TemplateDrawing.bar(ComponentDirection.blue)
                }
            }
            .frame(width: 390, height: 640)
            .environment(\.dynamicTypeSize, .accessibility5)
        }
        let plain = try TemplateDrawing.draw(grid(showsFilters: false))
        let filtered = try TemplateDrawing.draw(grid(showsFilters: true))
        let card = try #require(plain.rows(showing: ComponentDirection.red))
        let filters = try #require(filtered.rows(showing: ComponentDirection.blue))
        #expect(filters.lowerBound == card.lowerBound)
    }

    @Test(
        "At accessibility text sizes the filters stay on screen while the cards load, are none or failed, above them",
        arguments: [ContentPhase.loading, .empty, .failed]
    )
    func filtersStayWithoutCards(phase: ContentPhase) throws {
        let grid = GridTemplate(phase: phase) {
            Text(verbatim: "Card")
        } filters: {
            TemplateDrawing.bar(ComponentDirection.blue)
        } empty: {
            TemplateDrawing.bar(ComponentDirection.red)
        } failure: {
            TemplateDrawing.bar(ComponentDirection.red)
        }
        .frame(width: 390, height: 640)
        .environment(\.dynamicTypeSize, .accessibility5)
        let pixels = try TemplateDrawing.draw(grid)
        let filters = try #require(pixels.rows(showing: ComponentDirection.blue), "\(phase): no filters")
        guard phase != .loading else { return }
        let content = try #require(pixels.rows(showing: ComponentDirection.red), "\(phase): no app content")
        #expect(filters.upperBound < content.lowerBound, "\(phase)")
    }

    @Test("A card is the width between the margins, less the gutters, shared by the columns")
    func cardWidth() {
        let phone = TemplateArrangement(
            width: 390,
            sizeClass: .compact,
            layout: .standard,
            stacksContent: false
        )
        // 390 - 32 - 12 = 346, in two columns.
        #expect(GridTemplateLook.cardWidth(phone) == 173)
        #expect(GridTemplateLook.columns(phone).count == 2)
        let stacked = TemplateArrangement(
            width: 390,
            sizeClass: .compact,
            layout: .standard,
            stacksContent: true
        )
        #expect(GridTemplateLook.cardWidth(stacked) == 358)
        #expect(GridTemplateLook.columns(stacked).count == 1)
    }

    /// The requests for more a grid wrote to `sink`, first first.
    private static func requests(in sink: InMemoryLogSink) -> [String] {
        sink.entries
            .filter { $0.category == GridTemplateEvents.category && $0.message.hasPrefix("loadMoreRequested") }
            .map(\.message)
    }
}

/// A grid's width and text size, and how many columns it must lay out.
struct GridCase: Sendable {
    let width: CGFloat
    let textSize: DynamicTypeSize
    let columns: Int
}
