import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The grid template's modules, the app's own content stacked above the cards, each a group VoiceOver reads before
/// the grid and written once as it first comes into view, and its full-width rows, laid across the grid between the
/// cards before and after them, the grid still lazy.
extension GridTemplateTests {
    /// A colour no theme draws with: a third probe, beside red and blue.
    static let magenta: SRGBColor = 0xFF00FF

    @Test("A grid's items split into runs of cards in its columns and the rows the app lays across it, in order")
    func runs() {
        func kinds(_ spanning: [Bool]) -> [GridTemplateRun<Int>.Kind] {
            GridTemplateLook.runs(ids: Array(spanning.indices), spanning: spanning).map(\.kind)
        }
        #expect(kinds([]).isEmpty)
        #expect(kinds([false, false, false]) == [.cards(0..<3)])
        #expect(kinds([false, false, true, false, false]) == [.cards(0..<2), .fullWidth(2), .cards(3..<5)])
        #expect(kinds([true, false, false, true, true]) == [.fullWidth(0), .cards(1..<3), .fullWidth(3), .fullWidth(4)])
        let ids = GridTemplateLook.runs(ids: Array(0..<4), spanning: [true, false, true, false]).map(\.id)
        #expect(Set(ids).count == 4)
    }

    @Test("Runs are known by the app's items, not by position: cards added or taken away leave the runs as they were")
    func runIdentity() {
        let spanning = [false, false, true, false, false]
        let before = GridTemplateLook.runs(ids: ["a", "b", "shelf", "c", "d"], spanning: spanning)
        // A new card at the top: every item after it moves down one place.
        let prepended = GridTemplateLook.runs(
            ids: ["new", "a", "b", "shelf", "c", "d"],
            spanning: [false] + spanning
        )
        #expect(prepended.map(\.kind) == [.cards(0..<3), .fullWidth(3), .cards(4..<6)])
        #expect(prepended.map(\.id) == before.map(\.id), "the row and the cards after it keep their identities")
        // The first card after the row taken away: the run after it is still that run.
        let fewer = GridTemplateLook.runs(ids: ["a", "b", "shelf", "d"], spanning: [false, false, true, false])
        #expect(fewer.map(\.id) == before.map(\.id))
        // A row and a run of cards never share an identity, whatever moves.
        let rowFirst = GridTemplateLook.runs(ids: ["shelf", "a"], spanning: [true, false])
        #expect(rowFirst.map(\.id) == [.row("shelf"), .after("shelf")])
    }

    @Test(
        "A full-width row spans the grid between its margins, between the cards before and after it",
        arguments: ComponentDirection.directions
    )
    func fullWidthRow(direction: LayoutDirection) throws {
        let grid = GridTemplate {
            ForEach(0..<4, id: \.self) { card in
                TemplateDrawing.bar(ComponentDirection.red, height: 40)
                if card == 1 {
                    TemplateDrawing.bar(ComponentDirection.blue, height: 40)
                        .gridFullWidth()
                }
            }
        }
        .frame(width: 390, height: 640)
        let pixels = try TemplateDrawing.draw(grid, direction: direction)
        let arrangement = TemplateArrangement(width: 390, sizeClass: .compact, layout: .standard, stacksContent: false)
        let row = try #require(pixels.columnSpan(showing: ComponentDirection.blue))
        let rowRows = try #require(pixels.rowSpan(showing: ComponentDirection.blue))
        let cards = pixels.rows(showing: ComponentDirection.red)
        #expect(cards.contains { $0 < rowRows.lowerBound }, "the first two cards above it")
        #expect(cards.contains { $0 > rowRows.upperBound }, "the last two below it")
        // The row runs from the first column's leading edge to the last column's trailing edge, where the margins
        // start, as wide as the grid: two cards and the gutter between them.
        let firstCards = cards.filter { $0 < rowRows.lowerBound }
        let drawnAcross = (0..<pixels.width).filter { column in
            firstCards.contains { pixels.shows(ComponentDirection.red, column: column, row: $0) }
        }
        let columns = try #require(drawnAcross.first.flatMap { first in drawnAcross.last.map { first...$0 } })
        #expect(row == columns, "the row spans the columns")
        #expect(row.count == 390 - 2 * Int(arrangement.margin), "between the margins: \(row)")
        let oneCard = Int(GridTemplateLook.cardWidth(arrangement))
        #expect(abs(drawnAcross.count - 2 * oneCard) <= 2, "two cards, a gutter apart: \(drawnAcross.count)")
    }

    @Test("Modules stack above the header and the cards, a group's space apart, under the filters")
    func modulesStack() throws {
        let grid = GridTemplate {
            ForEach(0..<2, id: \.self) { _ in TemplateDrawing.bar(ComponentDirection.red, height: 40) }
        } modules: {
            TemplateDrawing.bar(ComponentDirection.blue, height: 60)
            TemplateDrawing.bar(Self.magenta, height: 60)
        }
        .frame(width: 390, height: 640)
        let pixels = try TemplateDrawing.draw(grid)
        let first = try #require(pixels.rowSpan(showing: ComponentDirection.blue))
        let second = try #require(pixels.rowSpan(showing: Self.magenta))
        let cards = try #require(pixels.rowSpan(showing: ComponentDirection.red))
        let space = Int(ResolvedTheme(theme: Theme.Family.solid.theme, settings: .standard).spacing.xLarge)
        #expect(second.lowerBound - first.upperBound - 1 == space)
        #expect(cards.lowerBound - second.upperBound - 1 == space)
    }

    @Test("Modules show with the cards, loaded or offline, never in their place: loading, empty or failed")
    func modulesShowWithTheCards() throws {
        func showsModule(_ phase: ContentPhase) throws -> Bool {
            let grid = GridTemplate(phase: phase) {
                TemplateDrawing.bar(ComponentDirection.red, height: 40)
            } modules: {
                TemplateDrawing.bar(ComponentDirection.blue, height: 60)
            } empty: {
                TemplateDrawing.bar(Self.magenta, height: 40)
            } failure: {
                TemplateDrawing.bar(Self.magenta, height: 40)
            }
            .frame(width: 390, height: 640)
            return try TemplateDrawing.draw(grid).rowSpan(showing: ComponentDirection.blue) != nil
        }
        #expect(try showsModule(.loaded))
        #expect(try showsModule(.offline(lastUpdated: nil)))
        #expect(try !showsModule(.loading))
        #expect(try !showsModule(.empty), "the app's empty content alone")
        #expect(try !showsModule(.failed), "the app's failure content alone")
    }

    @Test("Each module is written once at debug, by its index, as it first comes into view; never one out of view")
    func modulesWrittenOnce() async {
        let sink = InMemoryLogSink()
        func grid(_ phase: ContentPhase) -> some View {
            GridTemplate(phase: phase) {
                ForEach(0..<4, id: \.self) { card in Text(verbatim: "\(Written.appText) \(card)") }
            } modules: {
                ForEach(0..<3, id: \.self) { module in
                    // Two modules fill the screen, so the third is out of view.
                    Text(verbatim: "\(Written.appText) \(module)")
                        .frame(height: 400)
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(grid(.loaded))
        // Drawn again, and after a refresh: each module still once.
        stage.show(grid(.loaded))
        stage.show(grid(.loading))
        stage.show(grid(.loaded))
        await settle()
        let modules = sink.entries.filter {
            $0.category == GridTemplateEvents.category && $0.message.hasPrefix("module")
        }
        // A lazy stack brings what's in view in no set order.
        #expect(modules.map(\.message).sorted() == ["moduleVisible index=0", "moduleVisible index=1"])
        #expect(modules.allSatisfy { $0.level == .debug })
    }

    @Test("VoiceOver reads each module as a group of its own")
    func modulesAreGroups() {
        func groups(in view: some View) -> Int {
            AppliedAccessibilityReading.values(in: view).filter { $0 == GridTemplateLook.moduleAccessibility }.count
        }
        let plain = GridTemplate {
            Text(verbatim: "Card")
        }
        .frame(width: 390, height: 640)
        let withModules = GridTemplate {
            Text(verbatim: "Card")
        } modules: {
            Text(verbatim: "Hero")
            Text(verbatim: "Picks")
        }
        .frame(width: 390, height: 640)
        #expect(groups(in: withModules) - groups(in: plain) == 2)
    }
}
