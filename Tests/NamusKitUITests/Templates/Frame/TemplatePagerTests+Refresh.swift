import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A template's pager after a pull to refresh: the app's content is new, so a failed request is past whatever the
/// refresh brought, and the pager asks for more as the end comes into view.
extension TemplatePagerTests {
    @Test("A pull to refresh that brings fewer takes the failure away: the end coming into view asks again")
    func refreshWithFewer() async {
        let events = ListTemplateEvents(log: .disabled)
        let pager = TemplatePager()
        await pager.endAppeared(count: 60, loadMore: { throw Offline() }, events: events)?.value
        #expect(pager.failedRequest == 1)
        // People scroll back to the top to pull.
        pager.endDisappeared()
        let refreshes = HeldValue(0)
        let refresh = pager.refreshAction(running: { refreshes.value += 1 }, loadMore: {}, events: events)
        await refresh?()
        // The refresh brought the first page alone: 20 cards, fewer than the 60 the grid held as the request failed.
        #expect(pager.countChanged(to: 20, loadMore: {}, events: events) == nil, "the end is out of view")
        #expect(refreshes.value == 1, "the app's refresh ran")
        #expect(pager.failedRequest == nil, "Try Again goes")
        await pager.endAppeared(count: 20, loadMore: {}, events: events)?.value
        #expect(pager.requests == 2, "paging runs again")
    }

    @Test("A pull to refresh with the end still in view asks at once, as the end coming into view does")
    func refreshWithEndInView() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let pager = TemplatePager()
        await pager.endAppeared(count: 4, loadMore: { throw Offline() }, events: events)?.value
        #expect(pager.failedRequest == 1)
        let refresh = pager.refreshAction(running: {}, loadMore: {}, events: events)
        await refresh?()
        await settle()
        #expect(pager.failedRequest == nil)
        #expect(pager.requests == 2)
        #expect(sink.entries.last?.message == "loadMoreRequested request=2")
    }

    @Test("A pull to refresh where there's no more to ask for only takes the failure away")
    func refreshWithNoMore() async {
        let events = ListTemplateEvents(log: .disabled)
        let pager = TemplatePager()
        await pager.endAppeared(count: 4, loadMore: { throw Offline() }, events: events)?.value
        await pager.refreshAction(running: {}, loadMore: nil, events: events)?()
        #expect(pager.failedRequest == nil)
        #expect(pager.requests == 1)
        #expect(pager.refreshAction(running: nil, loadMore: {}, events: events) == nil, "no refresh, none to run")
    }

    @Test("A pull to refresh that returns while a request runs asks for the new content once that request ends")
    func refreshWhileRequesting() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let gate = LoadGate()
        let load: @MainActor () async -> Void = { await gate.load() }
        let pager = TemplatePager()
        let first = pager.endAppeared(count: 40, loadMore: load, events: events)
        await settle()
        // The refresh brings the first page alone while the request for more still runs, the end still in view.
        await pager.refreshAction(running: {}, loadMore: load, events: events)?()
        #expect(pager.countChanged(to: 20, loadMore: load, events: events) == nil, "one request at a time")
        gate.release()
        await first?.value
        await settle()
        #expect(pager.requests == 2, "the refresh's own request, once the one it found running ended")
        #expect(gate.started == 2)
        #expect(sink.entries.map(\.message) == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
        gate.open()
        await settle()
    }

    @Test("A request older than a pull to refresh that fails after it shows no Try Again on the new content")
    func failureBeforeRefreshIsPast() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let gate = LoadGate()
        let failing: @MainActor () async throws -> Void = {
            await gate.load()
            throw Offline()
        }
        let pager = TemplatePager()
        let first = pager.endAppeared(count: 40, loadMore: failing, events: events)
        await settle()
        await pager.refreshAction(running: {}, loadMore: failing, events: events)?()
        gate.release()
        await first?.value
        await settle()
        #expect(pager.failedRequest == nil, "no Try Again on the content the refresh brought")
        #expect(pager.requests == 2, "the refresh's own request runs, the end still in view")
        #expect(pager.isRequesting)
        let messages = sink.entries.map(\.message)
        #expect(messages.contains { $0.hasPrefix("pageFailed request=1 error=") }, "the failure is still written")
        #expect(messages.last == "loadMoreRequested request=2")
        gate.open()
        await settle()
    }

    @Test("A pull to refresh with no more to ask for, while a request runs, asks nothing as that request ends")
    func refreshWithNoMoreWhileRequesting() async {
        let events = ListTemplateEvents(log: .disabled)
        let gate = LoadGate()
        let pager = TemplatePager()
        let first = pager.endAppeared(count: 40, loadMore: { await gate.load() }, events: events)
        await settle()
        await pager.refreshAction(running: {}, loadMore: nil, events: events)?()
        gate.release()
        await first?.value
        await settle()
        #expect(pager.requests == 1)
        #expect(!pager.isRequesting)
    }

    @Test("Drawn, a grid's pull to refresh takes Try Again away and asks again, the end still in view")
    func gridRefreshAfterFailure() async throws {
        let attempts = HeldValue(0)
        let pull = HeldValue<RefreshAction?>(nil)
        let refresh: @MainActor () async -> Void = {}
        let drawn = DrawnAccessibility(
            GridTemplate(refresh: refresh, loadMore: Self.load(failing: 1, attempts: attempts)) {
                PullHolder(pull: pull)
                ForEach(1..<4, id: \.self) { card in Text(verbatim: "Card \(card)") }
            }
            .environment(\.locale, Locale(identifier: "en"))
            .frame(width: 390, height: 640)
        )
        let retry = TemplatePagerLook.retryAccessibility
        await Self.drawAgain(drawn) { drawn.applied.contains(retry) }
        #expect(drawn.applied.contains(retry), "Try Again after the failed request")
        let pullToRefresh = try #require(pull.value)
        await pullToRefresh()
        await Self.drawAgain(drawn) { attempts.value == 2 && !drawn.applied.contains(retry) }
        #expect(attempts.value == 2, "asked again after the refresh, with no more cards than before")
        #expect(!drawn.applied.contains(retry), "the refresh took Try Again away")
    }
}

/// A card that keeps the pull to refresh its template offers, so a test pulls as a person does.
private struct PullHolder: View {
    let pull: HeldValue<RefreshAction?>

    @Environment(\.refresh) private var refresh

    var body: some View {
        Text(verbatim: "Card 0")
            .onAppear { pull.value = refresh }
    }
}
