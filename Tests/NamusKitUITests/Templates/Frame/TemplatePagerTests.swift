import NamusKitCore
import NamusKitUITesting
import Testing
@testable import NamusKitUI

/// A template's pager: when the end of its content coming into view, the content's count changing and a request
/// returning ask the app for more, and when they don't, so paging neither stops for good nor asks in a loop.
@MainActor
struct TemplatePagerTests {
    @Test("The end coming into view asks for more, numbered from 1, never while a request runs, and again once it ends")
    func asksOnceAtATime() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let gate = LoadGate()
        let pager = TemplatePager()
        let first = pager.endAppeared(count: 4, loadMore: { await gate.load() }, events: events)
        #expect(first != nil)
        #expect(pager.isRequesting)
        // The end comes into view again while the request runs: nothing more.
        #expect(pager.endAppeared(count: 4, loadMore: { await gate.load() }, events: events) == nil)
        gate.open()
        await first?.value
        #expect(!pager.isRequesting)
        // The request brought nothing, so the same count: the end coming into view asks again.
        _ = await pager.endAppeared(count: 4, loadMore: { await gate.load() }, events: events)?.value
        #expect(pager.requests == 2)
        #expect(gate.started == 2)
        #expect(gate.cancelled == 0)
        #expect(sink.entries.map(\.message) == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
    }

    @Test("A request that brought rows asks again as it returns, the end still in view; one that brought none stops")
    func asksAgainAsItReturns() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let gate = LoadGate()
        let pager = TemplatePager()
        let first = pager.endAppeared(count: 2, loadMore: { await gate.load() }, events: events)
        // Its rows are drawn while it runs: counted, not asked for.
        #expect(pager.countChanged(to: 4, loadMore: { await gate.load() }, events: events) == nil)
        #expect(pager.requests == 1)
        gate.open()
        await first?.value
        await settle()
        // It came back with the end still in view and two rows more than it began with: the follow-up, which brought
        // none, so nothing more.
        #expect(pager.requests == 2)
        #expect(gate.finished == 2)
        #expect(!pager.isRequesting)
        #expect(sink.entries.map(\.message) == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
    }

    @Test("Rows drawn after their request returned ask again, with the end still in view, as SwiftUI draws them after")
    func asksAgainAsRowsAreDrawn() async {
        let gate = LoadGate(isOpen: true)
        let events = ListTemplateEvents(log: .disabled)
        let pager = TemplatePager()
        await pager.endAppeared(count: 2, loadMore: { await gate.load() }, events: events)?.value
        #expect(pager.requests == 1, "it returned before its rows were drawn: nothing to tell yet")
        await pager.countChanged(to: 4, loadMore: { await gate.load() }, events: events)?.value
        #expect(pager.requests == 2)
        // Drawn again with the same rows, as for any other change: nothing.
        #expect(pager.countChanged(to: 4, loadMore: { await gate.load() }, events: events) == nil)
        #expect(pager.requests == 2)
    }

    @Test("A request that returns once the end has gone out of view asks nothing more until the end comes back")
    func waitsForTheEnd() async {
        let gate = LoadGate()
        let events = ListTemplateEvents(log: .disabled)
        let pager = TemplatePager()
        let first = pager.endAppeared(count: 2, loadMore: { await gate.load() }, events: events)
        pager.countChanged(to: 4, loadMore: { await gate.load() }, events: events)
        pager.endDisappeared()
        gate.open()
        await first?.value
        await settle()
        #expect(pager.requests == 1)
        // Out of view, rows drawn ask nothing either.
        #expect(pager.countChanged(to: 6, loadMore: { await gate.load() }, events: events) == nil)
        await pager.endAppeared(count: 6, loadMore: { await gate.load() }, events: events)?.value
        #expect(pager.requests == 2)
    }

    @Test("A row the app takes away as a request starts and puts back as it fails asks once more at most, then waits")
    func countComingBackWaitsForTheEnd() async {
        let gate = LoadGate(isOpen: true)
        let load: @MainActor () async -> Void = { await gate.load() }
        let events = ListTemplateEvents(log: .disabled)
        let pager = TemplatePager()
        // Three rows with the end in view: the first request, which fails, so the app shows a retry row.
        await pager.endAppeared(count: 3, loadMore: load, events: events)?.value
        let second = pager.countChanged(to: 4, loadMore: load, events: events)
        #expect(pager.requests == 2, "the retry row took the count past the one the first request began with")
        // The second request starts, and the app takes its retry row away; it fails, and the app puts the row back.
        pager.countChanged(to: 3, loadMore: load, events: events)
        await second?.value
        await settle()
        pager.countChanged(to: 4, loadMore: load, events: events)
        await settle()
        #expect(pager.requests == 2, "the count never went past the one the second request began with")
        // The end comes into view again, as after a pull to refresh: one request more.
        pager.endDisappeared()
        await pager.endAppeared(count: 4, loadMore: load, events: events)?.value
        #expect(pager.requests == 3)
    }
}
