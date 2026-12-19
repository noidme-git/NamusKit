import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The grid template's requests for more cards: one at a time, never cancelled by a card that arrives, asked again
/// while the end stays in view only once the grid holds more cards than when the request began, and never in a loop.
extension GridTemplateTests {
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

    @Test("A card that arrives while a request runs neither cancels it nor starts another: it's asked for once it ends")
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
        #expect(Self.requests(in: sink) == ["loadMoreRequested request=1"], "none while the first runs")
        gate.open()
        await settle()
        // The first came back with a card more and the end still in view: the follow-up, which brings nothing.
        #expect(Self.requests(in: sink) == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
        #expect(gate.started == 2)
        #expect(gate.finished == 2)
        #expect(gate.cancelled == 0)
    }

    @Test("A grid whose requests bring cards, its end still in view, asks again as each returns, until one brings none")
    func asksAgainWhileCardsCome() async {
        let sink = InMemoryLogSink()
        let source = CardSource(cards: 2, adding: 2, upTo: 6)
        let loadMore: @MainActor () async -> Void = { source.load() }
        func grid() -> some View {
            GridTemplate(loadMore: loadMore) {
                ForEach(0..<source.cards, id: \.self) { card in
                    Text(verbatim: "\(LogCoverageTests.appText) \(card)")
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(grid())
        // Each request ends at once; the grid is drawn again with what it brought, as the app's state changing does.
        for _ in 0..<5 {
            await settle()
            stage.show(grid())
        }
        await settle()
        #expect(Self.requests(in: sink) == [
            "loadMoreRequested request=1", "loadMoreRequested request=2", "loadMoreRequested request=3"
        ])
        #expect(source.cards == 6)
    }

    @Test("A grid of 2 cards whose requests bring 2 more asks again as each returns, until the cards push its end away")
    func asksAgainUntilTheEndLeaves() async {
        let sink = InMemoryLogSink()
        let source = CardSource(cards: 2, adding: 2, upTo: 100)
        let loadMore: @MainActor () async -> Void = { source.load() }
        func grid() -> some View {
            GridTemplate(loadMore: loadMore) {
                ForEach(0..<source.cards, id: \.self) { _ in
                    TemplateDrawing.bar(ComponentDirection.red, height: 280)
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(grid())
        for _ in 0..<5 {
            await settle()
            stage.show(grid())
        }
        await settle()
        let asked = Self.requests(in: sink).count
        #expect(asked >= 2, "a row of cards leaves the end in view, so it asks again as the first request returns")
        // The cards have pushed the end out of view, a little past the screen's edge as a lazy stack keeps it: the
        // last request brought cards, yet drawing them asks nothing more, though the app has more to give.
        stage.show(grid())
        await settle()
        stage.show(grid())
        await settle()
        #expect(Self.requests(in: sink).count == asked)
        #expect(source.cards < 100)
    }

    @Test("A grid whose request brings no cards asks once, however often it's drawn while its end stays in view")
    func asksOnceWhenNoCardsCome() async {
        let sink = InMemoryLogSink()
        let source = CardSource(cards: 2, adding: 2, upTo: 2)
        let loadMore: @MainActor () async -> Void = { source.load() }
        func grid() -> some View {
            GridTemplate(loadMore: loadMore) {
                ForEach(0..<source.cards, id: \.self) { card in
                    Text(verbatim: "\(LogCoverageTests.appText) \(card)")
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(grid())
        for _ in 0..<5 {
            await settle()
            stage.show(grid())
        }
        await settle()
        #expect(Self.requests(in: sink) == ["loadMoreRequested request=1"])
        #expect(source.loads == 1)
    }

    @Test("A grid whose app hides a retry card as each request starts and shows it as it fails asks twice at most")
    func retryCardAsksTwiceAtMost() async {
        let sink = InMemoryLogSink()
        let pages = FailingPages()
        let loadMore: @MainActor () async -> Void = { await pages.load() }
        func grid(_ phase: ContentPhase = .loaded) -> some View {
            GridTemplate(phase: phase, loadMore: loadMore) {
                ForEach(0..<2, id: \.self) { card in Text(verbatim: "\(LogCoverageTests.appText) \(card)") }
                if pages.showsRetry {
                    Text(verbatim: "Couldn't load more")
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(grid())
        // Offline: each request is drawn as it runs, its retry card gone, and again once it fails, the card back.
        for _ in 0..<4 {
            await settle()
            stage.show(grid())
            pages.failWaiting()
            await settle()
            stage.show(grid())
        }
        #expect(Self.requests(in: sink) == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
        #expect(pages.loads == 2)
        // The end comes into view again, as after a pull to refresh: it asks once more.
        stage.show(grid(.loading))
        stage.show(grid())
        await settle()
        pages.failWaiting()
        await settle()
        #expect(Self.requests(in: sink).count == 3)
        #expect(pages.loads == 3)
    }

    /// The requests for more a grid wrote to `sink`, first first.
    private static func requests(in sink: InMemoryLogSink) -> [String] {
        sink.entries
            .filter { $0.category == GridTemplateEvents.category && $0.message.hasPrefix("loadMoreRequested") }
            .map(\.message)
    }
}

/// An app's cards, as the paging tests stand in for them: each load adds a few, up to a last one, and ends at once.
@MainActor
private final class CardSource {
    /// How many cards the app has.
    private(set) var cards: Int
    /// How many times it was asked for more.
    private(set) var loads = 0

    private let adding: Int
    private let limit: Int

    /// `cards` cards, each load adding `adding` more, up to `limit` in all.
    init(cards: Int, adding: Int, upTo limit: Int) {
        self.cards = cards
        self.adding = adding
        self.limit = limit
    }

    /// The app's request for more: what the grid runs as its `loadMore`.
    func load() {
        loads += 1
        cards = min(cards + adding, limit)
    }
}

/// An app whose every request for more fails, as while offline: it takes its "Couldn't load more" card away as a
/// request starts and shows it again as the request fails, so the count falls and comes back around each request.
@MainActor
private final class FailingPages {
    /// Whether the app shows its card for a request that failed.
    private(set) var showsRetry = false

    /// The requests, each waiting until the test fails it.
    private let gate = LoadGate()

    /// How many requests started.
    var loads: Int {
        gate.started
    }

    /// The app's request for more: what the grid runs as its `loadMore`.
    func load() async {
        showsRetry = false
        await gate.load()
        showsRetry = true
    }

    /// Fails the request that's waiting, if one is.
    func failWaiting() {
        gate.release()
    }
}
